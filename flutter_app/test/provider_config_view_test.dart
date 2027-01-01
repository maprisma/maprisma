import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/core_client.g.dart';
import 'package:maprisma/provider_config_view.dart';
import 'package:maprisma/connections_view.dart';
import 'package:maprisma/app_theme.dart';
import 'package:maprisma/app_look.dart';
import 'package:maprisma_core/src/provider_config.dart';
import 'support/provider_config_fixture.dart';

void main() {
  final shots = Platform.environment['MAPRISMA_CONFIG_SHOTS'];
  if (shots != null) {
    setUpAll(() async {
      final fonts = Platform.environment['MAPRISMA_SHOT_FONTS']!;
      for (final (family, file) in [
        ('Roboto', 'Roboto-Regular.ttf'),
        ('MaterialIcons', 'MaterialIcons-Regular.otf'),
      ]) {
        final loader = FontLoader(family)
          ..addFont(
            File(
              '$fonts/$file',
            ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
          );
        await loader.load();
      }
    });
  }
  late Map<String, dynamic> facts, draft;
  late List<(String, Map<String, dynamic>)> calls;
  late CoreClient client;
  final jobs = <String, Map<String, dynamic>>{};
  setUp(() {
    facts = configurationFixture('llamacpp');
    draft = {};
    calls = [];
    jobs.clear();
    client = CoreClient.fromCall((method, params) async {
      calls.add((method, Map.of(params)));
      if (method == 'models.config_check') {
        return {
          ...ConfigMath(
            facts,
            '${params['model']}',
          ).validate(params['values'] as Map),
          if (facts['writable'] != true) 'snippet': facts['snippet'],
        };
      }
      if (method == 'models.config_preview') {
        return {
          'ok': true,
          'plan': 'preview',
          'files': [],
          'links_add': [],
          'links_remove': [],
        };
      }
      if (method == 'models.validate_draft') return {'task': 'draft-test'};
      if (method == 'models.benchmark') {
        jobs['benchmark'] = {
          ...params,
          'direct': {'correct': true, 'ms': 450},
          'agent_run': {'correct': true, 'ms': 620},
          'file_run': {'correct': true, 'ms': 1000, 'tool': true},
          'advice': 'keep',
        };
        return {'task': 'benchmark'};
      }
      if (method == 'models.measure') {
        jobs['measure'] = {
          'model': params['model'],
          'recommended': 32768,
          'samples': [
            {'ctx': 32768, 'gpu': 100, 'tg': 175.4},
          ],
        };
        return {'task': 'measure'};
      }
      if (method == 'models.config') {
        facts = configurationFixture(
          '${facts['key']}',
          model: '${params['model']}',
          profile: '${params['profile']}',
        );
        jobs['read'] = facts;
        return {'task': 'read'};
      }
      if (method == 'models.config_ask') {
        jobs['ask'] = {
          'summary': 'Fits this PC',
          'values': {'ctx-size': 16384},
          'reasons': {'ctx-size': 'Leaves headroom'},
          'config_proposal': 'ai-handle',
          'sources': ['https://example.com/provider-docs'],
        };
        return {'task': 'ask'};
      }
      if (method == 'tasks.status') {
        return {'state': 'done', 'result': jobs[params['task']]};
      }
      if (method == 'tasks.cancel') return {'state': 'stopped'};
      throw StateError(method);
    });
  });
  Future<void> mount(
    WidgetTester tester, {
    Future<bool> Function(Map<String, dynamic>, Map<String, dynamic>)? apply,
    double width = 1050,
    Brightness brightness = Brightness.light,
    GlobalKey? boundary,
  }) async {
    tester.view.resetPhysicalSize();
    await tester.binding.setSurfaceSize(Size(width, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: appTheme(
            brightness,
            fonts: shots == null
                ? const {}
                : const {'ui': 'Roboto', 'mono': 'Roboto'},
          ),
          home: Scaffold(
            body: Column(
              children: [
                WindowHeader(
                  title: 'Configuration · ${facts['runtime']}',
                  tr: (s) => s,
                  onBack: () {},
                ),
                Expanded(
                  child: ProviderConfigurationView(
                    facts: facts,
                    client: client,
                    draft: draft,
                    tr: (s) => s,
                    onClose: () {},
                    onApply: apply ?? (p, o) async => false,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'comparison distinguishes the proposed draft from tested settings',
    (tester) async {
      facts['comparison'] = true;
      draft['values'] = <String, dynamic>{'ctx-size': 8192};
      await mount(tester);
      expect(
        find.textContaining('The comparison tested the current settings.'),
        findsOneWidget,
      );
      expect(
        calls.any(
          (call) =>
              call.$1 == 'connections.apply' ||
              call.$1 == 'models.config_preview',
        ),
        isFalse,
      );
    },
  );

  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  if (Platform.isLinux) {
    group('Test draft', () {
      const key = ValueKey('config-test-draft');
      final button = find.byKey(key);
      const model = 'Qwen 7B Q4';
      const measurement = {
        'context': 16384,
        'tested_tokens': 16128,
        'rounds': 3,
        'complete': true,
        'startup_ms': 990,
        'warm_ms': 324,
        'tokens_per_second': 176.3,
        'device': 'Vulkan0',
        'peaks': {'cpu_c': 63.25, 'hotspot_c': 81},
      };
      setUp(() {
        facts = configurationFixture('llamacpp', model: model);
        facts['current']['ctx-size'] = 131072;
        draft['values'] = <String, dynamic>{'ctx-size': 16384};
        jobs['draft-test'] = measurement;
      });
      Future<void> open(WidgetTester tester) async {
        await mount(tester);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(calls.where((c) => c.$1 == 'models.validate_draft'), isEmpty);
      }

      const compare = ValueKey('config-compare-draft');
      const table = ValueKey('config-draft-comparison');
      final saved = {
        ...measurement,
        'context': 131072,
        'complete': false,
        'startup_ms': 910,
        'warm_ms': 267,
        'tokens_per_second': 203.8,
        'retrieved': [true, false, true],
      };
      const proposed = {
        ...measurement,
        'retrieved': [false, true, false],
      };
      final paired = {
        'current': saved,
        'draft': proposed,
        'peaks': {'cpu_c': 71, 'hotspot_c': 83},
      };

      for (final width in [460.0, 1050.0]) {
        testWidgets(
          'compares matched retrieval and times at width $width without applying',
          (tester) async {
            jobs['draft-test'] = paired;
            await mount(tester, width: width);
            await tester.pump(const Duration(milliseconds: 300));
            await tester.pumpAndSettle();
            expect(
              calls.where((c) => c.$1 == 'models.validate_draft'),
              isEmpty,
            );
            expect(find.textContaining('two private servers'), findsOneWidget);
            await tap(tester, compare);
            expect(
              calls.where((c) => c.$1 == 'models.validate_draft').single.$2,
              {
                'key': 'llamacpp',
                'model': model,
                'values': {'ctx-size': 16384},
                'compare': true,
              },
            );
            expect(find.byKey(table), findsOneWidget);
            for (final text in [
              'Current',
              'Draft',
              '131,072 tokens',
              '16,384 tokens',
              '16,128 tokens · Partial',
              '16,128 tokens',
              '910 ms',
              '990 ms',
              '267 ms',
              '324 ms',
              '203.8 tokens/s',
              '176.3 tokens/s',
              'Near the start',
              'In the middle',
              'Near the end',
              '2 / 3',
              '1 / 3',
            ]) {
              expect(
                find.descendant(
                  of: find.byKey(table),
                  matching: find.text(text),
                ),
                findsOneWidget,
              );
            }
            final rows = tester.widget<Table>(find.byKey(table)).children;
            expect(
              rows.last.children.map(
                (c) => ((c as Padding).child as Text).data,
              ),
              ['Near the end', 'Passed', 'Failed'],
            );
            expect(
              find.textContaining('Some codes were missed.'),
              findsOneWidget,
            );
            expect(
              find.textContaining('The full window remains unverified.'),
              findsOneWidget,
            );
            expect(
              find.text('Peak readings · CPU 71.0 °C · GPU hotspot 83.0 °C'),
              findsOneWidget,
            );
            expect(
              find.text('AMD Radeon RX 7900 XTX · Vulkan0'),
              findsOneWidget,
            );
            expect(
              calls.where(
                (c) => [
                  'models.config_preview',
                  'connections.apply',
                ].contains(c.$1),
              ),
              isEmpty,
            );
            expect(draft['_approvedContext'], isNull);
            expect(tester.takeException(), isNull);
            await tap(tester, const ValueKey('config-reset'));
            expect(find.byKey(table), findsNothing);
          },
        );
      }
      testWidgets('a smaller saved context limits the draft sample', (
        tester,
      ) async {
        facts['current']['ctx-size'] = 4096;
        jobs['draft-test'] = {
          'current': {
            ...proposed,
            'context': 4096,
            'tested_tokens': 3840,
            'retrieved': [true, true, true],
          },
          'draft': {
            ...proposed,
            'tested_tokens': 3840,
            'complete': false,
            'retrieved': [true, true, true],
          },
        };
        await open(tester);
        await tap(tester, compare);
        expect(find.text('3 / 3'), findsNWidgets(2));
        expect(find.text('3,840 tokens · Partial'), findsOneWidget);
        expect(find.textContaining('Some codes were missed.'), findsNothing);
        expect(
          find.textContaining('The full window remains unverified.'),
          findsOneWidget,
        );
        await tap(tester, const ValueKey('profile-coding'));
        expect(find.byKey(table), findsNothing);
      });
      testWidgets(
        'rejects mismatched samples, devices, codes and incomplete results',
        (tester) async {
          await open(tester);
          for (final result in <Map<String, dynamic>>[
            measurement,
            {'draft': proposed},
            {...paired, 'current': 'bad'},
            for (final edit in [
              {'context': 65536},
              {'tested_tokens': 16383},
              {'device': 'Vulkan1'},
              {'complete': true},
              {
                'retrieved': [false, true],
              },
              {
                'retrieved': [true, 0, true],
              },
              {'rounds': 2},
            ])
              {
                ...paired,
                'current': {...saved, ...edit},
              },
          ]) {
            jobs['draft-test'] = result;
            await tap(tester, compare);
            expect(
              find.textContaining('could not verify this draft'),
              findsOneWidget,
            );
            expect(find.byKey(table), findsNothing);
            expect(find.text('Input target reached'), findsNothing);
          }
          jobs['draft-test'] = {...paired, 'refused': 'changed'};
          await tap(tester, compare);
          expect(find.byKey(table), findsNothing);
          expect(
            find.textContaining('The model or configuration changed'),
            findsOneWidget,
          );
          expect(
            tester.widget<OutlinedButton>(find.byKey(compare)).onPressed,
            isNull,
          );
        },
      );
      testWidgets('invalid saved parallel count permits only the new draft', (
        tester,
      ) async {
        facts['current']['parallel'] = 2;
        draft['values']['parallel'] = 1;
        await open(tester);
        expect(
          find.textContaining('Comparison requires a saved context'),
          findsOneWidget,
        );
        expect(
          tester.widget<OutlinedButton>(find.byKey(compare)).onPressed,
          isNull,
        );
        expect(tester.widget<OutlinedButton>(button).onPressed, isNotNull);
      });
      testWidgets(
        'comparison cancellation ignores late results from the second server',
        (tester) async {
          final original = client;
          final done = Completer<Map<String, dynamic>>();
          var statusCalls = 0;
          client = CoreClient.fromCall((method, params) async {
            if (method == 'tasks.status') {
              if (statusCalls++ == 0) {
                return {'state': 'running', 'fraction': .63};
              }
              return done.future;
            }
            return original.transport.call(method, params);
          });
          await open(tester);
          await tap(tester, compare);
          await tester.pump(const Duration(milliseconds: 250));
          expect(find.text('63%'), findsOneWidget);
          expect(find.byKey(compare), findsNothing);
          await tap(tester, key);
          expect(calls.where((c) => c.$1 == 'tasks.cancel').single.$2, {
            'task': 'draft-test',
          });
          done.complete({'state': 'done', 'result': paired});
          await tester.pumpAndSettle();
          expect(find.byKey(table), findsNothing);
          expect(find.text('Cancelled'), findsOneWidget);
        },
      );

      testWidgets('exact edits, private GPU and warm timing without approval', (
        tester,
      ) async {
        facts.remove('defaults');
        draft['values']['parallel'] = null;
        await open(tester);
        expect(
          find.textContaining('A temporary private server'),
          findsOneWidget,
        );
        expect(
          find.textContaining('The test does not apply or approve'),
          findsOneWidget,
        );
        await tap(tester, key);
        expect(calls.where((c) => c.$1 == 'models.validate_draft').single.$2, {
          'key': 'llamacpp',
          'model': model,
          'values': {'ctx-size': 16384, 'parallel': null},
        });
        expect(find.text('Input target reached'), findsOneWidget);
        for (final v in [
          '16,128 tokens',
          '16,384 tokens',
          '990 ms',
          '324 ms',
          '176.3 tokens/s',
          'Peak readings · CPU 63.3 °C · GPU hotspot 81.0 °C',
          'AMD Radeon RX 7900 XTX · Vulkan0',
        ]) {
          expect(find.text(v), findsOneWidget);
        }
        expect(draft['_approvedContext'], isNull);
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('config-apply')))
              .onPressed,
          isNull,
        );
        expect(calls.where((c) => c.$1 == 'models.config_preview'), isEmpty);
        await tap(tester, const ValueKey('profile-coding'));
        expect(find.text('Input target reached'), findsNothing);
        expect(find.text('324 ms'), findsNothing);
      });

      testWidgets('partial coverage stays explicit and disappears on edit', (
        tester,
      ) async {
        draft['values']['ctx-size'] = 65536;
        jobs['draft-test'] = {
          ...measurement,
          'context': 65536,
          'tested_tokens': 32768,
          'complete': false,
        };
        await open(tester);
        await tap(tester, key);
        expect(
          find.textContaining('The full window remains unverified.'),
          findsOneWidget,
        );
        expect(find.text('Input target reached'), findsNothing);
        expect(find.text('32,768 tokens'), findsOneWidget);
        await tap(tester, const ValueKey('config-advanced'));
        await tester.enterText(
          find.byKey(const ValueKey('config-ctx-size')),
          '8192',
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.text('32,768 tokens'), findsNothing);
        await tap(tester, const ValueKey('config-reset'));
        expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      });

      testWidgets('requires writable model, skips global configuration', (
        tester,
      ) async {
        facts = configurationFixture('llamacpp');
        await open(tester);
        expect(button, findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        facts = configurationFixture('llamacpp', model: model)
          ..['writable'] = false;
        await open(tester);
        expect(button, findsNothing);
      });

      testWidgets('rejects invalid edits and multiple requests', (
        tester,
      ) async {
        draft['values']['parallel'] = 2;
        await open(tester);
        expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        draft['values'] = {'ctx-size': 16384, 'unverified': true};
        await open(tester);
        expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      });

      testWidgets('safe refusals and stale settings require a fresh read', (
        tester,
      ) async {
        jobs['draft-test'] = {'refused': 'capacity'};
        await open(tester);
        await tap(tester, key);
        expect(find.textContaining('not enough capacity'), findsOneWidget);
        jobs['draft-test'] = {'refused': 'changed'};
        await tap(tester, key);
        expect(
          find.textContaining('The model or configuration changed'),
          findsOneWidget,
        );
        expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
        await tester.ensureVisible(find.text('Read again'));
        await tester.tap(find.text('Read again'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('The model or configuration changed'),
          findsNothing,
        );
      });

      testWidgets('stale before startup blocks review', (tester) async {
        final original = client;
        client = CoreClient.fromCall((method, params) async {
          if (method == 'models.validate_draft') return {'error': 'stale'};
          return original.transport.call(method, params);
        });
        facts['current']['ctx-size'] = 8192;
        await open(tester);
        await tap(tester, key);
        expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('config-apply')))
              .onPressed,
          isNull,
        );
        expect(
          find.textContaining('The model or configuration changed'),
          findsOneWidget,
        );
        expect(calls.where((c) => c.$1 == 'tasks.status'), isEmpty);
      });

      testWidgets('malformed report and thermal stop cannot imply success', (
        tester,
      ) async {
        jobs['draft-test'] = {...measurement, 'rounds': 2};
        await open(tester);
        await tap(tester, key);
        expect(
          find.textContaining('could not verify this draft'),
          findsOneWidget,
        );
        expect(find.text('Input target reached'), findsNothing);
        jobs['draft-test'] = {
          'refused':
              'Temperature limit reached. Let the PC cool down before retrying.',
        };
        await tap(tester, key);
        expect(find.textContaining('Let the PC cool down'), findsOneWidget);
        expect(find.text('Input target reached'), findsNothing);
      });

      testWidgets('progress, provider readings and cancellation', (
        tester,
      ) async {
        final original = client;
        client = CoreClient.fromCall((method, params) async {
          if (method == 'tasks.status') {
            return {'state': 'running', 'fraction': 0.67};
          }
          if (method == 'models.monitor') {
            calls.add((method, params));
            return {
              'current': {'gpu_busy_percent': 49},
            };
          }
          return original.transport.call(method, params);
        });
        await open(tester);
        await tap(tester, key);
        expect(calls.where((c) => c.$1 == 'models.monitor').first.$2, {
          'key': 'llamacpp',
        });
        expect(find.text('67%'), findsOneWidget);
        expect(find.textContaining('GPU load 49%'), findsOneWidget);
        await tap(tester, key);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Cancelled'), findsOneWidget);
        expect(calls.where((c) => c.$1 == 'tasks.cancel').single.$2, {
          'task': 'draft-test',
        });
      });

      testWidgets('closing during startup cancels the late task', (
        tester,
      ) async {
        final original = client, started = Completer<Map<String, dynamic>>();
        client = CoreClient.fromCall((method, params) async {
          if (method == 'models.validate_draft') return started.future;
          return original.transport.call(method, params);
        });
        await open(tester);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
        started.complete({'task': 'late'});
        await tester.pump();
        expect(calls.where((c) => c.$1 == 'tasks.cancel').single.$2, {
          'task': 'late',
        });
        expect(tester.takeException(), isNull);
      });
    });

    group('Ollama draft', () {
      const key = ValueKey('config-test-draft');
      const compare = ValueKey('config-compare-draft');
      const table = ValueKey('config-draft-comparison');
      const ctx = 'OLLAMA_CONTEXT_LENGTH';
      const parallel = 'OLLAMA_NUM_PARALLEL';
      const loaded = 'OLLAMA_MAX_LOADED_MODELS';
      const row = {
        'context': 4096,
        'tested_tokens': 3679,
        'rounds': 3,
        'complete': false,
        'device': 'Ollama GPU',
        'startup_ms': 700,
        'warm_ms': 327,
        'tokens_per_second': 157.3,
        'retrieved': [true, false, true],
      };
      final saved = {
        ...row,
        'context': 8192,
        'retrieved': [true, true, true],
      };
      setUp(() {
        facts = configurationFixture('ollama');
        facts['current'][ctx] = 8192;
        draft['values'] = <String, dynamic>{ctx: 4096};
        jobs['draft-test'] = row;
      });

      Future<void> open(WidgetTester tester, {double width = 1050}) async {
        await mount(tester, width: width);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(calls.where((c) => c.$1 == 'models.validate_draft'), isEmpty);
      }

      testWidgets('measures a selected model while keeping edits global', (
        tester,
      ) async {
        (facts['models'] as List).add({'name': 'Second model'});
        facts['current'][ctx] = null;
        facts['current'][parallel] = null;
        facts['current'][loaded] = null;
        await open(tester);
        expect(
          find.textContaining('private Bubblewrap sandbox'),
          findsOneWidget,
        );
        expect(
          find.textContaining('affects all Ollama models'),
          findsOneWidget,
        );
        expect(find.textContaining('an explicit context'), findsOneWidget);
        expect(
          tester.widget<OutlinedButton>(find.byKey(compare)).onPressed,
          isNull,
        );
        await tap(tester, const ValueKey('benchmark-model-Qwen 7B Q4'));
        await tester.tap(find.text('Second model').last);
        await tester.pumpAndSettle();
        await tap(tester, key);
        expect(calls.where((c) => c.$1 == 'models.validate_draft').single.$2, {
          'key': 'ollama',
          'model': 'Second model',
          'values': {ctx: 4096},
        });
        expect(
          calls.where((c) => c.$1 == 'models.config_check').last.$2['model'],
          '',
        );
        expect(find.text('3,679 tokens · Partial'), findsOneWidget);
        expect(find.text('2 / 3'), findsOneWidget);
        expect(find.text('Failed'), findsOneWidget);
        expect(
          find.textContaining('cannot confirm the GPU identity'),
          findsOneWidget,
        );
        expect(find.textContaining('Ollama GPU'), findsNothing);
        expect(find.text('Input target reached'), findsNothing);
        await tap(tester, const ValueKey('benchmark-model-Second model'));
        await tester.tap(find.text('Qwen 7B Q4').last);
        await tester.pumpAndSettle();
        expect(find.byKey(table), findsNothing);
        expect(draft['values'], {ctx: 4096});
      });

      testWidgets(
        'compares measured input for the bound model without approval',
        (tester) async {
          (facts['models'] as List).add({'name': 'Agent model'});
          facts['testModel'] = 'Agent model';
          draft['values'].addAll(<String, dynamic>{
            'OLLAMA_KV_CACHE_TYPE': 'q8_0',
            'OLLAMA_FLASH_ATTENTION': '1',
          });
          jobs['draft-test'] = {
            'current': saved,
            'draft': row,
            'peaks': {'gpu_c': 68},
          };
          await open(tester, width: 460);
          expect(
            find.textContaining('same three hidden codes'),
            findsOneWidget,
          );
          await tap(tester, compare);
          expect(
            calls.where((c) => c.$1 == 'models.validate_draft').single.$2,
            {
              'key': 'ollama',
              'model': 'Agent model',
              'values': {
                ctx: 4096,
                'OLLAMA_KV_CACHE_TYPE': 'q8_0',
                'OLLAMA_FLASH_ATTENTION': '1',
              },
              'compare': true,
            },
          );
          expect(find.text('3,679 tokens · Partial'), findsNWidgets(2));
          expect(find.text('3 / 3'), findsOneWidget);
          expect(find.text('2 / 3'), findsOneWidget);
          expect(find.text('Peak readings · GPU 68.0 °C'), findsOneWidget);
          expect(
            find.textContaining('The full window remains unverified.'),
            findsOneWidget,
          );
          expect(draft['_approvedContext'], isNull);
          expect(calls.where((c) => c.$1 == 'models.config_preview'), isEmpty);
          expect(tester.takeException(), isNull);
          await tap(tester, const ValueKey('profile-coding'));
          expect(find.byKey(key), findsNothing);
          expect(find.byKey(compare), findsNothing);
        },
      );

      testWidgets('requires safe settings for each run separately', (
        tester,
      ) async {
        for (final change in [
          {ctx: 1024},
          {ctx: null},
          {parallel: 2},
          {loaded: 2},
        ]) {
          draft['values'] = <String, dynamic>{ctx: 4096, ...change};
          await open(tester);
          expect(find.textContaining('one loaded model'), findsOneWidget);
          for (final k in [key, compare]) {
            expect(
              tester.widget<OutlinedButton>(find.byKey(k)).onPressed,
              isNull,
            );
          }
          await tester.pumpWidget(const SizedBox.shrink());
        }
        facts['current'][loaded] = 2;
        draft['values'] = <String, dynamic>{ctx: 2048, loaded: 1};
        await open(tester);
        expect(
          tester.widget<OutlinedButton>(find.byKey(key)).onPressed,
          isNotNull,
        );
        expect(
          tester.widget<OutlinedButton>(find.byKey(compare)).onPressed,
          isNull,
        );
      });

      testWidgets('rejects invalid reports and mismatched input counts', (
        tester,
      ) async {
        await open(tester);
        for (final bad in [
          {'tested_tokens': 0},
          {'tested_tokens': 3841},
          {'complete': true},
          {'context': 8192},
          {'device': 'Vulkan0'},
          {
            'retrieved': [true, true, 1],
          },
        ]) {
          jobs['draft-test'] = {...row, ...bad};
          await tap(tester, key);
          expect(find.byKey(table), findsNothing);
          expect(
            find.textContaining('could not verify this draft'),
            findsOneWidget,
          );
        }
        jobs['draft-test'] = {
          'current': {...saved, 'tested_tokens': 3678},
          'draft': row,
        };
        await tap(tester, compare);
        expect(find.byKey(table), findsNothing);
        expect(
          find.textContaining('could not verify this draft'),
          findsOneWidget,
        );
      });
    });

    group('Strata contexts', () {
      const compare = ValueKey('strata-compare-contexts');
      const table = ValueKey('config-draft-comparison');
      const measurement = {
        'tested_tokens': 1749,
        'rounds': 3,
        'complete': false,
        'device': 'Strata GPU',
        'startup_ms': 730,
        'warm_ms': 341,
        'tokens_per_second': 164.5,
        'retrieved': [true, false, true],
      };
      const saved = {...measurement, 'context': 131072};
      const target = {...measurement, 'context': 32768};
      late Map entry;
      setUp(() {
        facts = configurationFixture('strata')..['writable'] = false;
        entry = (facts['models'] as List).single as Map;
        entry['comparison_context'] = 131072;
        entry['comparison_targets'] = [32768, 65536];
        jobs['draft-test'] = {'current': saved, 'draft': target};
      });

      Future<void> open(WidgetTester tester, {double width = 1050}) async {
        await mount(tester, width: width);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(calls.where((c) => c.$1 == 'models.validate_draft'), isEmpty);
      }

      testWidgets(
        'compares only a chosen window and keeps the launch preset read-only',
        (tester) async {
          entry['comparison_targets'] = [
            131072,
            16384,
            '65536',
            32768,
            32768,
            65536,
          ];
          jobs['draft-test'] = {
            'current': saved,
            'draft': {...measurement, 'context': 65536},
            'peaks': {'gpu_c': 76},
          };
          await open(tester, width: 460);
          expect(find.text('Saved context · 131,072 tokens'), findsOneWidget);
          expect(find.textContaining('Bubblewrap'), findsOneWidget);
          expect(find.textContaining('3,072 MiB'), findsOneWidget);
          expect(find.textContaining('up to 2,048 tokens'), findsOneWidget);
          expect(find.text('Measure and tune'), findsOneWidget);
          expect(find.text('Test draft'), findsNothing);
          expect(find.byKey(const ValueKey('config-apply')), findsNothing);
          final picker = find.byType(DropdownButtonFormField<int>);
          final items = tester
              .widget<DropdownButton<int>>(
                find.descendant(
                  of: picker,
                  matching: find.byType(DropdownButton<int>),
                ),
              )
              .items!;
          expect(items.map((item) => item.value), [32768, 65536]);
          await tap(tester, const ValueKey('strata-target-Qwen 7B Q4-32768'));
          await tester.tap(find.text('65,536 tokens').last);
          await tester.pumpAndSettle();
          await tap(tester, compare);
          expect(
            calls.where((c) => c.$1 == 'models.validate_draft').single.$2,
            {
              'key': 'strata',
              'model': 'Qwen 7B Q4',
              'values': {'context': 65536},
              'compare': true,
            },
          );
          expect(find.byKey(table), findsOneWidget);
          expect(find.text('Draft'), findsNothing);
          expect(find.text('1,749 tokens · Partial'), findsNWidgets(2));
          expect(find.text('2 / 3'), findsNWidgets(2));
          expect(find.text('Peak readings · GPU 76.0 °C'), findsOneWidget);
          expect(
            find.textContaining('The full window remains unverified.'),
            findsOneWidget,
          );
          await tap(tester, const ValueKey('strata-target-Qwen 7B Q4-65536'));
          await tester.tap(find.text('32,768 tokens').last);
          await tester.pumpAndSettle();
          expect(find.byKey(table), findsNothing);
          expect(draft['values'], isEmpty);
          expect(calls.where((c) => c.$1 == 'models.config_preview'), isEmpty);
        },
      );

      testWidgets('changing models drops the old comparison and target', (
        tester,
      ) async {
        (facts['models'] as List).add({'name': 'Unsupported'});
        await open(tester);
        await tap(tester, compare);
        expect(find.byKey(table), findsOneWidget);
        await tap(tester, const ValueKey('benchmark-model-Qwen 7B Q4'));
        await tester.tap(find.text('Unsupported').last);
        await tester.pumpAndSettle();
        expect(find.byKey(table), findsNothing);
        expect(find.byKey(compare), findsNothing);
        await tap(tester, const ValueKey('provider-measure'));
        expect(
          calls.where((c) => c.$1 == 'models.measure').single.$2['model'],
          'Unsupported',
        );
      });

      testWidgets(
        'agent-bound model and no fallback on missing or invalid windows',
        (tester) async {
          facts['testModel'] = 'Agent model';
          await open(tester);
          expect(find.byKey(compare), findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
          final agent = <String, Object>{
            'name': 'Agent model',
            'comparison_context': 131072,
            'comparison_targets': [131072, 8192, '65536'],
          };
          (facts['models'] as List).add(agent);
          await open(tester);
          expect(find.byKey(compare), findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
          agent['comparison_targets'] = [32768];
          agent['comparison_context'] = 8192;
          await open(tester);
          expect(find.byKey(compare), findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
          agent['comparison_context'] = 131072;
          await open(tester);
          await tap(tester, compare);
          expect(
            calls
                .where((c) => c.$1 == 'models.validate_draft')
                .single
                .$2['model'],
            'Agent model',
          );
          expect(find.byKey(table), findsOneWidget);
        },
      );

      testWidgets('monitoring and cancellation ignore late measurements', (
        tester,
      ) async {
        final original = client;
        final done = Completer<Map<String, dynamic>>();
        var statusCalls = 0;
        client = CoreClient.fromCall((method, params) async {
          if (method == 'tasks.status') {
            if (statusCalls++ == 0) {
              return {'state': 'running', 'fraction': .63};
            }
            return done.future;
          }
          if (method == 'models.monitor') {
            calls.add((method, params));
            return {
              'current': {'gpu_busy_percent': 41},
            };
          }
          return original.transport.call(method, params);
        });
        await open(tester);
        await tap(tester, compare);
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('63%'), findsOneWidget);
        expect(find.textContaining('GPU load 41%'), findsOneWidget);
        expect(calls.where((c) => c.$1 == 'models.monitor').single.$2, {
          'key': 'strata',
        });
        expect(
          tester
              .widget<DropdownButtonFormField<int>>(
                find.byType(DropdownButtonFormField<int>),
              )
              .onChanged,
          isNull,
        );
        await tap(tester, compare);
        expect(calls.where((c) => c.$1 == 'tasks.cancel').single.$2, {
          'task': 'draft-test',
        });
        done.complete({'state': 'done', 'result': jobs['draft-test']});
        await tester.pumpAndSettle();
        expect(find.byKey(table), findsNothing);
        expect(find.text('Cancelled'), findsOneWidget);
      });

      testWidgets('rejects invalid results and stale settings', (tester) async {
        await open(tester);
        for (final bad in [
          {'tested_tokens': 2049},
          {'tested_tokens': 0},
          {'complete': true},
          {'context': 65536},
          {'device': 'Ollama GPU'},
          {
            'retrieved': [true, false],
          },
        ]) {
          jobs['draft-test'] = {
            'current': {...saved, if (bad.containsKey('tested_tokens')) ...bad},
            'draft': {...target, ...bad},
          };
          await tap(tester, compare);
          expect(find.byKey(table), findsNothing);
          expect(
            find.textContaining('could not compare these contexts'),
            findsOneWidget,
          );
        }
        jobs['draft-test'] = {
          'current': saved,
          'draft': {...target, 'tested_tokens': 1748},
        };
        await tap(tester, compare);
        expect(find.byKey(table), findsNothing);
        jobs['draft-test'] = {'refused': 'changed'};
        await tap(tester, compare);
        expect(
          find.textContaining('The model or configuration changed'),
          findsOneWidget,
        );
        expect(
          tester.widget<OutlinedButton>(find.byKey(compare)).onPressed,
          isNull,
        );
      });
    });
  }

  Future<void> runBenchmark(WidgetTester tester) async {
    facts['setup'] = {
      'provider': facts['runtime'],
      'paths': [
        {'agent': 'pi', 'model': 'Qwen 7B Q4', 'benchmark': true},
      ],
    };
    await mount(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Benchmark · pi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Everyday use').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cool and quiet').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run benchmark'));
    await tester.pumpAndSettle();
  }

  if (Platform.isLinux) {
    testWidgets(
      'a successful benchmark offers the exact goal as a draft only',
      (tester) async {
        await runBenchmark(tester);
        expect(calls.where((c) => c.$1 == 'models.config'), isEmpty);
        expect(draft['values'], isEmpty);
        await tap(tester, const ValueKey('benchmark-draft'));
        final read = calls.singleWhere((c) => c.$1 == 'models.config');
        expect(read.$2, {
          'key': 'llamacpp',
          'profile': 'quiet',
          'model': 'Qwen 7B Q4',
        });
        expect(draft['profile'], 'quiet');
        expect(draft['values'], isNotEmpty);
        expect(
          calls.where(
            (c) =>
                c.$1 == 'models.config_preview' || c.$1 == 'connections.apply',
          ),
          isEmpty,
        );
      },
    );

    testWidgets('benchmark skips a stale or changed draft at click time', (
      tester,
    ) async {
      await runBenchmark(tester);
      final button = find.byKey(const ValueKey('benchmark-draft'));
      expect(button, findsOneWidget);
      draft['values'] = <String, dynamic>{'ctx-size': 8192};
      await tap(tester, const ValueKey('benchmark-draft'));
      expect(calls.where((c) => c.$1 == 'models.config'), isEmpty);
      expect(draft['values'], {'ctx-size': 8192});
    });

    testWidgets('a failed tool check cannot fill a draft', (tester) async {
      final original = client;
      client = CoreClient.fromCall((method, params) async {
        final reply = await original.transport.call(method, params);
        if (method == 'models.validate_draft') return {'task': 'draft-test'};
        if (method == 'models.benchmark') {
          jobs['benchmark']!['file_run']['tool'] = false;
        }
        return reply;
      });
      await runBenchmark(tester);
      expect(find.byKey(const ValueKey('benchmark-draft')), findsNothing);
      expect(find.textContaining('File tool missing'), findsOneWidget);
    });

    testWidgets('the benchmark leaves edited configuration alone', (
      tester,
    ) async {
      draft['values'] = <String, dynamic>{'ctx-size': 8192};
      await runBenchmark(tester);
      expect(find.byKey(const ValueKey('benchmark-draft')), findsNothing);
      expect(draft['values'], {'ctx-size': 8192});
    });
  }

  testWidgets(
    'Agent uses the connected Ollama model and never falls back to the first model',
    (tester) async {
      facts = configurationFixture('ollama');
      (facts['models'] as List).add({'name': 'Second model'});
      facts['testModel'] = 'Second model';
      facts['setup'] = {
        'shared': ['pi', 'hermes'],
        'selectedAgent': 'pi',
        'paths': [
          {'agent': 'pi', 'model': 'Second model'},
        ],
      };
      await mount(tester);
      expect(find.textContaining('pi, hermes'), findsOneWidget);
      final selector = find.byKey(
        const ValueKey('benchmark-model-Second model'),
      );
      if (!Platform.isLinux) {
        expect(selector, findsNothing);
        expect(find.byKey(const ValueKey('provider-measure')), findsNothing);
        return;
      }
      expect(selector, findsOneWidget);
      expect(
        tester.widget<DropdownButtonFormField<String>>(selector).onChanged,
        isNull,
      );
      await tap(tester, const ValueKey('provider-measure'));
      expect(
        calls.where((c) => c.$1 == 'models.measure').single.$2['model'],
        'Second model',
      );
      // Simulate a rescan where only the first model remains.
      await tap(tester, const ValueKey('profile-coding'));
      expect(draft['profile'], 'coding');
      expect(find.byKey(const ValueKey('provider-measure')), findsNothing);
      await tap(tester, const ValueKey('profile-quiet'));
      expect(draft['profile'], 'quiet');
      expect(find.byKey(const ValueKey('provider-measure')), findsNothing);
    },
  );

  testWidgets(
    'Ollama measures the chosen model and changes only the draft on request',
    (tester) async {
      facts = configurationFixture('ollama');
      await mount(tester);
      final button = find.byKey(const ValueKey('provider-measure'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        calls.where((c) => c.$1 == 'models.measure').single.$2['model'],
        'Qwen 7B Q4',
      );
      expect(find.textContaining('175.4'), findsOneWidget);
      expect(draft['values']['OLLAMA_CONTEXT_LENGTH'], isNot(32768));
      final use = find.byKey(const ValueKey('use-tested-context'));
      await tester.ensureVisible(use);
      await tester.tap(use);
      await tester.pumpAndSettle();
      expect(draft['values']['OLLAMA_CONTEXT_LENGTH'], 32768);
      expect(calls.any((c) => c.$1 == 'models.config_preview'), isFalse);
    },
    skip: !Platform.isLinux,
  );

  testWidgets(
    'missing model details never look like free memory or a usable draft',
    (tester) async {
      facts = configurationFixture('ollama')..['models'] = [];
      facts.addAll(ConfigMath(facts, '').recommend('balanced'));
      await mount(tester);
      expect(find.text('Model weights: Unknown'), findsOneWidget);
      expect(find.text('KV cache: Unknown'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey('config-recommended')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('config-apply')))
            .onPressed,
        isNull,
      );
      expect(find.textContaining('No reliable estimate'), findsOneWidget);
    },
  );
  testWidgets('launch-only providers give guidance without unusable goals', (
    tester,
  ) async {
    facts = configurationFixture('strata')
      ..['writable'] = false
      ..['snippet'] = 'strata launch';
    await mount(tester);
    expect(find.textContaining('Run strata launch'), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-fast')), findsNothing);
    expect(find.byKey(const ValueKey('config-ask')), findsNothing);
    expect(find.text('Model configuration'), findsNothing);
    expect(find.byKey(const ValueKey('config-apply')), findsNothing);
  });
  testWidgets('a provider without batch controls explains equivalent goals', (
    tester,
  ) async {
    facts = configurationFixture('ollama');
    await mount(tester);
    await tap(tester, const ValueKey('profile-sustained'));
    expect(find.textContaining('Different goals'), findsOneWidget);
    expect(find.textContaining('Use smaller batches'), findsNothing);
    expect(draft['values']['OLLAMA_CONTEXT_LENGTH'], 131072);
  });
  testWidgets('picking a goal fills a local draft without writing it', (
    tester,
  ) async {
    await mount(tester);
    for (final entry in {
      'fast': 131072,
      'sustained': 131072,
      'long_context': 131072,
      'balanced': 131072,
    }.entries) {
      await tap(tester, ValueKey('profile-${entry.key}'));
      expect(draft['values']['ctx-size'], entry.value);
      expect(find.textContaining('Maximum that fits'), findsOneWidget);
    }
    expect(
      calls.where(
        (c) => ['models.config_preview', 'connections.apply'].contains(c.$1),
      ),
      isEmpty,
    );
  });
  for (final saved in [0, 262144]) {
    testWidgets('a smaller draft needs consent with inherited context $saved', (
      tester,
    ) async {
      facts = configurationFixture('llamacpp', model: 'Qwen 7B Q4')
        ..['overrides'] = <String>[];
      facts['current']['ctx-size'] = saved;
      await mount(tester);
      await tap(tester, const ValueKey('config-recommended'));
      expect(draft['values']['ctx-size'], 131072);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('config-apply')))
            .onPressed,
        isNull,
      );
      await tap(tester, const ValueKey('show-shorter'));
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('confirm-shorter')),
            )
            .value,
        isFalse,
      );
      expect(calls.where((c) => c.$1 == 'models.config_preview'), isEmpty);
      expect(facts['current']['ctx-size'], saved);
    });
  }
  testWidgets('recommended values, typed edits and reset are validated', (
    tester,
  ) async {
    await mount(tester);
    final apply = find.byKey(const ValueKey('config-apply'));
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    await tap(tester, const ValueKey('config-recommended'));
    expect(draft['values']['ctx-size'], 131072);
    expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
    await tap(tester, const ValueKey('config-advanced'));
    final field = find.byKey(const ValueKey('config-ctx-size'));
    await tester.enterText(field, '2048');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(draft['values']['ctx-size'], 2048);
    expect(find.byKey(const ValueKey('config-ctx-size')), findsOneWidget);
    await tap(tester, const ValueKey('config-reset'));
    expect(draft['values'], isEmpty);
    expect(tester.widget<FilledButton>(apply).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'AI web opt-in and exact provenance survive Cancel; edits drop it',
    (tester) async {
      final previews = <Map>[];
      await mount(
        tester,
        apply: (p, o) async {
          previews.add(p);
          return false;
        },
      );
      await tap(tester, const ValueKey('config-web'));
      await tap(tester, const ValueKey('config-ask'));
      expect(
        calls.lastWhere((c) => c.$1 == 'models.config_ask').$2['web_search'],
        true,
      );
      expect(draft['config_proposal'], 'ai-handle');
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('config-apply')))
            .onPressed,
        isNull,
      );
      expect(find.text('Your value: 16,384'), findsOneWidget);
      await tap(tester, const ValueKey('show-shorter'));
      await tap(tester, const ValueKey('confirm-shorter'));
      await tap(tester, const ValueKey('config-apply'));
      expect(previews.length, 1);
      expect(draft['config_proposal'], 'ai-handle');
      expect(
        calls.lastWhere((c) => c.$1 == 'models.config_preview').$2['values'],
        {'ctx-size': 16384},
      );
      expect(
        calls
            .lastWhere((c) => c.$1 == 'models.config_preview')
            .$2['config_proposal'],
        'ai-handle',
      );
      final input = find.byKey(const ValueKey('config-ctx-size'));
      await tester.ensureVisible(input);
      await tester.enterText(input, '24576');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(draft.containsKey('config_proposal'), false);
      expect(find.text('From Ask AI'), findsNothing);
    },
  );
  testWidgets('scope/profile edits refresh; advanced/default controls work', (
    tester,
  ) async {
    await mount(tester);
    await tap(tester, const ValueKey('profile-long_context'));
    expect(
      calls.lastWhere((c) => c.$1 == 'models.config').$2['profile'],
      'long_context',
    );
    final chooser = find.byKey(const ValueKey('config-model-*'));
    await tester.ensureVisible(chooser);
    await tester.tap(chooser);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Qwen 7B Q4').last);
    await tester.pumpAndSettle();
    expect(draft['model'], 'Qwen 7B Q4');
    await tap(tester, const ValueKey('config-advanced'));
    await tap(tester, const ValueKey('default-ctx-size'));
    expect(draft['values'].containsKey('ctx-size'), true);
    expect(draft['values']['ctx-size'], isNull);
    expect(
      tester
          .widget<TextFormField>(find.byKey(const ValueKey('config-ctx-size')))
          .controller!
          .text,
      '',
    );
    expect(find.byKey(const ValueKey('config-threads')), findsOneWidget);
  });
  testWidgets(
    'special chip replaces numeric text without leaving a stale value',
    (tester) async {
      await mount(tester);
      final input = find.byKey(const ValueKey('config-gpu-layers'));
      await tester.enterText(input, '20');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(ChoiceChip, 'all'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(draft['values']['gpu-layers'], 'all');
      expect(tester.widget<TextFormField>(input).controller!.text, '');
    },
  );
  testWidgets(
    'return from a cancelled review retains facts for the selected profile',
    (tester) async {
      await mount(tester);
      await tap(tester, const ValueKey('profile-long_context'));
      await tap(tester, const ValueKey('config-advanced'));
      await tester.enterText(
        find.byKey(const ValueKey('config-ctx-size')),
        '24576',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
      facts = configurationFixture('llamacpp');
      await mount(tester);
      await tap(tester, const ValueKey('config-advanced'));
      expect(draft['profile'], 'long_context');
      expect(draft['values']['ctx-size'], 24576);
      expect(find.text('q4_0'), findsWidgets);
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const ValueKey('config-ctx-size')),
            )
            .controller!
            .text,
        '24576',
      );
    },
  );
  testWidgets('stale preview shows Read again and disables Apply', (
    tester,
  ) async {
    final base = client;
    client = CoreClient.fromCall(
      (method, params) => method == 'models.config_preview'
          ? Future.value({'error': 'stale'})
          : base.transport.call(method, params),
    );
    await mount(tester);
    await tap(tester, const ValueKey('config-advanced'));
    await tester.enterText(
      find.byKey(const ValueKey('config-ctx-size')),
      '16384',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tap(tester, const ValueKey('config-apply'));
    await tester.ensureVisible(find.text('Read again'));
    await tester.pumpAndSettle();
    expect(
      find.text('Read the configuration again before applying.'),
      findsWidgets,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('config-apply')))
          .onPressed,
      isNull,
    );
  });
  for (final immediate in [true, false]) {
    testWidgets('stale AI ${immediate ? 'reply' : 'job'} asks to read again', (
      tester,
    ) async {
      final base = client;
      client = CoreClient.fromCall((method, params) async {
        if (method == 'models.config_ask') {
          return immediate ? {'error': 'stale'} : {'task': 'stale-ask'};
        }
        if (method == 'tasks.status' && params['task'] == 'stale-ask') {
          return {
            'state': 'done',
            'result': {'error': 'stale'},
          };
        }
        return base.transport.call(method, params);
      });
      await mount(tester);
      await tap(tester, const ValueKey('config-recommended'));
      await tap(tester, const ValueKey('config-ask'));
      expect(
        find.text('Read the configuration again before applying.'),
        findsWidgets,
      );
      expect(
        find.text('The helper did not return a valid configuration.'),
        findsNothing,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('config-apply')))
            .onPressed,
        isNull,
      );
      await tester.ensureVisible(find.text('Read again'));
      await tester.tap(find.text('Read again'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        find.text('Read the configuration again before applying.'),
        findsNothing,
      );
    });
  }
  testWidgets('switching to a local helper clears and disables web research', (
    tester,
  ) async {
    await mount(tester);
    await tap(tester, const ValueKey('config-web'));
    expect(
      tester
          .widget<CheckboxListTile>(find.byKey(const ValueKey('config-web')))
          .value,
      true,
    );
    final chooser = find.byType(DropdownButton<String>).last;
    await tester.ensureVisible(chooser);
    await tester.tap(chooser);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local helper').last);
    await tester.pumpAndSettle();
    final web = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('config-web')),
    );
    expect(web.value, false);
    expect(web.onChanged, isNull);
    await tap(tester, const ValueKey('config-ask'));
    expect(
      calls.lastWhere((c) => c.$1 == 'models.config_ask').$2['web_search'],
      false,
    );
  });
  testWidgets('facts reload clears web opt-in when its helper is unavailable', (
    tester,
  ) async {
    final base = client;
    client = CoreClient.fromCall((method, params) async {
      if (method == 'models.config_ask') return {'error': 'stale'};
      if (method == 'models.measure') {
        jobs['measure'] = {
          'model': params['model'],
          'recommended': 32768,
          'samples': [
            {'ctx': 32768, 'gpu': 100, 'tg': 175.4},
          ],
        };
        return {'task': 'measure'};
      }
      if (method == 'models.config') {
        jobs['read-local'] = {
          ...configurationFixture('llamacpp'),
          'helpers': [
            {
              'command': 'local-helper',
              'name': 'Local helper',
              'local': true,
              'web_search': false,
            },
          ],
        };
        return {'task': 'read-local'};
      }
      return base.transport.call(method, params);
    });
    await mount(tester);
    await tap(tester, const ValueKey('config-web'));
    expect(
      tester
          .widget<CheckboxListTile>(find.byKey(const ValueKey('config-web')))
          .value,
      true,
    );
    await tap(tester, const ValueKey('config-ask'));
    await tester.ensureVisible(find.text('Read again'));
    await tester.tap(find.text('Read again'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final web = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('config-web')),
    );
    expect(web.onChanged, isNull);
    expect(web.value, false);
  });
  testWidgets(
    'Apply disables immediately during typed and stepper validation',
    (tester) async {
      await mount(tester);
      await tap(tester, const ValueKey('config-recommended'));
      final apply = find.byKey(const ValueKey('config-apply'));
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
      await tap(tester, const ValueKey('config-advanced'));
      final field = find.byKey(const ValueKey('config-ctx-size'));
      await tester.ensureVisible(field);
      await tester.enterText(field, '16384');
      await tester.pump();
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('increase-ctx-size')));
      await tester.pump();
      expect(tester.widget<FilledButton>(apply).onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
    },
  );
  for (final provider in ['llamacpp', 'vllm', 'ollama']) {
    testWidgets('$provider shows only its own build information', (
      tester,
    ) async {
      facts = {...configurationFixture(provider), 'build': 'vulkan'};
      await mount(tester);
      expect(
        find.textContaining('Build:'),
        provider == 'llamacpp' ? findsOneWidget : findsNothing,
      );
      if (provider == 'llamacpp') {
        expect(find.text('Build: Vulkan'), findsOneWidget);
      }
    });
  }
  for (final width in [1050.0, 500.0]) {
    testWidgets('special value stays beside its field at width $width', (
      tester,
    ) async {
      await mount(tester, width: width);
      final field = tester.getRect(
        find.byKey(const ValueKey('config-gpu-layers')),
      );
      final chip = tester.getRect(find.widgetWithText(ChoiceChip, 'all'));
      expect(chip.left, greaterThanOrEqualTo(field.right - 1));
      expect(
        (chip.center.dy - field.center.dy).abs(),
        lessThan(field.height / 2),
      );
      expect(tester.takeException(), isNull);
    });
  }
  for (final width in [500.0, 680.0, 700.0, 720.0, 1050.0, 1400.0]) {
    testWidgets('Jan inputs and both special choices work at width $width', (
      tester,
    ) async {
      facts = configurationFixture('jan');
      await mount(tester, width: width);
      final setting = (facts['schema'] as List).cast<Map>().singleWhere(
        (s) => (s['special'] as List? ?? const []).length == 2,
      );
      final id = '${setting['id']}';
      final field = find.byKey(ValueKey('config-$id'));
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();

      void checkSpace() {
        final fieldRect = tester.getRect(field);
        // RenderEditable excludes the decoration's padding and step buttons.
        final editable = tester
            .state<EditableTextState>(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .renderEditable;
        expect(editable.size.width, greaterThanOrEqualTo(64));
        for (final v in [-2, -1]) {
          final chip = find.byKey(ValueKey('special-$id-$v'));
          expect(chip.hitTestable(), findsOneWidget);
          final chipRect = tester.getRect(chip);
          expect(chipRect.right, lessThanOrEqualTo(width));
          expect(chipRect.left, greaterThanOrEqualTo(fieldRect.right - 1));
          expect(
            (chipRect.center.dy - fieldRect.center.dy).abs(),
            lessThan(fieldRect.height / 2),
          );
        }
        expect(tester.takeException(), isNull);
      }

      checkSpace();
      await tester.enterText(field, '20');
      await tester.pump(const Duration(milliseconds: 300));
      expect(draft['values'][id], 20);
      await tap(tester, ValueKey('increase-$id'));
      expect(draft['values'][id], 21);
      expect(tester.widget<TextFormField>(field).controller!.text, '21');
      for (final v in [-2, -1]) {
        await tap(tester, ValueKey('special-$id-$v'));
        expect(draft['values'][id], v);
        expect(tester.widget<TextFormField>(field).controller!.text, '$v');
        checkSpace();
      }
      await tap(tester, ValueKey('increase-$id'));
      expect(draft['values'][id], 0);
      expect(tester.widget<TextFormField>(field).controller!.text, '0');
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('advice-only provider shows a copyable snippet and no Apply', (
    tester,
  ) async {
    facts = configurationFixture('vllm');
    await mount(tester, width: 500);
    expect(find.byKey(const ValueKey('config-apply')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('copy-config-snippet')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('vllm serve'), findsOneWidget);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('copy-config-snippet')));
    await tester.pumpAndSettle();
    expect(copied, contains('vllm serve'));
    expect(tester.takeException(), isNull);
  });
  testWidgets('cancelled AI job ignores its late proposal', (tester) async {
    final lateResult = Completer<Map<String, dynamic>>();
    final base = client;
    client = CoreClient.fromCall((method, params) async {
      if (method == 'models.config_ask') return {'task': 'late'};
      if (method == 'tasks.status' && params['task'] == 'late') {
        return lateResult.future;
      }
      if (method == 'tasks.cancel') {
        calls.add((method, params));
        return {'ok': true};
      }
      return base.transport.call(method, params);
    });
    await mount(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('config-ask')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('config-ask')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.ensureVisible(find.text('Cancel'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls.any((c) => c.$1 == 'tasks.cancel'), true);
    lateResult.complete({
      'state': 'done',
      'result': {
        'values': {'ctx-size': 16384},
        'config_proposal': 'late-handle',
      },
    });
    await tester.pumpAndSettle();
    expect(draft['values'], isEmpty);
    expect(draft.containsKey('config_proposal'), false);
  });
  testWidgets(
    'invalid values block Apply; transient warning stays reviewable',
    (tester) async {
      await mount(tester);
      await tap(tester, const ValueKey('config-advanced'));
      await tester.enterText(
        find.byKey(const ValueKey('config-ctx-size')),
        '-1',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('config-apply')))
            .onPressed,
        isNull,
      );
      await tester.enterText(
        find.byKey(const ValueKey('config-ctx-size')),
        '16384',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('config-apply')))
            .onPressed,
        isNotNull,
      );
    },
  );
  testWidgets(
    'warnings need acknowledgement and busy keeps both actions disabled',
    (tester) async {
      var confirmed = 0, restart = false;
      final plan = <String, dynamic>{
        'files': [],
        'links_add': [],
        'links_remove': [],
        'restart': 'service',
        'warnings': [
          {'key': 'ctx', 'text': 'Memory warning'},
        ],
      };
      Widget review(bool busy) => MaterialApp(
        home: Scaffold(
          body: ConnectionReview(
            plan: plan,
            tr: (s) => s,
            busy: busy,
            onConfirm: () => confirmed++,
            onCancel: () {},
            restartLabel: 'Restart now',
            onRestartChanged: (v) => restart = v,
          ),
        ),
      );
      await tester.pumpWidget(review(false));
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byKey(const ValueKey('configuration-warning-ack')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('configuration-restart')));
      await tester.pumpAndSettle();
      expect(restart, true);
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      expect(confirmed, 1);
      await tester.pumpWidget(review(true));
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Cancel'))
            .onPressed,
        isNull,
      );
    },
  );
  if (shots != null) {
    for (final provider in ['llamacpp', 'ollama', 'vllm']) {
      for (final mode in Brightness.values) {
        testWidgets('capture $provider ${mode.name}', (tester) async {
          facts = configurationFixture(provider);
          final boundary = GlobalKey();
          await mount(
            tester,
            boundary: boundary,
            brightness: mode,
            width: 1280,
          );
          await tester.runAsync(() async {
            final image =
                await (boundary.currentContext!.findRenderObject()
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 1);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            Directory(shots).createSync(recursive: true);
            File(
              '$shots/configuration-$provider-${mode.name}.png',
            ).writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
        });
      }
    }
  }
}
