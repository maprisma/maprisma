import 'dart:io';
import 'package:maprisma/settings_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget view(
    Map<String, dynamic> settings,
    List<Map> checkers,
    void Function(Map<String, dynamic>) onUpdate,
  ) => MaterialApp(
    home: Scaffold(
      body: SettingsView(
        section: 'all',
        settings: {
          'language': 'auto',
          'look': 'adwaita',
          'map_layers': ['agents'],
          ...settings,
        },
        busy: false,
        tr: (key) => key,
        checkers: checkers,
        unitName: 'fixture-providers.service',
        onBack: () {},
        onUpdate: (values) async => onUpdate(values),
      ),
    ),
  );

  testWidgets('automatic tuning defaults off and saves explicit consent', (
    tester,
  ) async {
    Map<String, dynamic>? updated;
    await tester.pumpWidget(view({}, [], (values) => updated = values));
    final tile = find.byKey(const ValueKey('llama-auto-tune'));
    await tester.scrollUntilVisible(tile, 250, scrollable: settingsList);
    final control = tester.widget<SwitchListTile>(tile);
    expect(control.value, isFalse);
    control.onChanged!(true);
    expect(updated, {'llama_auto_tune': true});
  }, skip: !Platform.isLinux);

  testWidgets('local LLMs with their agents and the agent for AI checks', (
    tester,
  ) async {
    Map<String, dynamic>? updated;
    await tester.pumpWidget(
      view(
        {'providers_with_agents': true, 'ai_checks_agent': 'codex'},
        [
          {'command': 'claude', 'name': 'Claude Code'},
          {'command': 'codex', 'name': 'Codex'},
        ],
        (values) => updated = values,
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Start local LLMs with their agents'),
      250,
      scrollable: settingsList,
    );
    expect(
      find.textContaining('(user service fixture-providers.service)'),
      findsOneWidget,
    );
    final watch = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Start local LLMs with their agents'),
    );
    expect(watch.value, isTrue);
    watch.onChanged!(false);
    expect(updated, {'providers_with_agents': false});
    await tester.scrollUntilVisible(
      find.text('Agent for AI checks'),
      250,
      scrollable: settingsList,
    );
    await tester.scrollUntilVisible(
      find.text('Codex'),
      100,
      scrollable: settingsList,
    );
    await tester.pumpAndSettle();
    expect(find.text('Codex'), findsOneWidget); // the saved one is shown
    await tester.tap(find.text('Codex'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claude Code').last);
    await tester.pumpAndSettle();
    expect(updated, {'ai_checks_agent': 'claude'});
  });

  testWidgets('no agent that can check: none installed', (tester) async {
    await tester.pumpWidget(view({}, const [], (_) {}));
    await tester.scrollUntilVisible(
      find.text('Agent for AI checks'),
      250,
      scrollable: settingsList,
    );
    expect(find.text('None installed'), findsOneWidget);
  });

  testWidgets('notify when an agent turns red, on by default', (tester) async {
    Map<String, dynamic>? updated;
    await tester.pumpWidget(view({}, const [], (values) => updated = values));
    await tester.scrollUntilVisible(
      find.text('Notify when red'),
      250,
      scrollable: settingsList,
    );
    final notify = tester.widget<SwitchListTile>(
      find.byKey(const ValueKey('warn-notify')),
    );
    expect(notify.value, isTrue);
    notify.onChanged!(false);
    expect(updated, {'warn_notify': false});
  });

  testWidgets('the local helper: the suggestion marked, a choice saved', (
    tester,
  ) async {
    Map<String, dynamic>? updated;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsView(
            section: 'all',
            settings: const {
              'language': 'auto',
              'look': 'adwaita',
              'map_layers': ['agents'],
            },
            busy: false,
            tr: (key) => key,
            checkers: const [],
            helpers: const {
              // Only model servers: no agent is ever a local helper (2.2.8).
              'candidates': [
                {
                  'key': {'runtime': 'llamacpp', 'port': 8080, 'model': 'big'},
                  'label': 'llama.cpp at 127.0.0.1:8080 · big',
                },
                {
                  'key': {
                    'runtime': 'llamacpp',
                    'port': 8080,
                    'model': 'small',
                  },
                  'label': 'llama.cpp at 127.0.0.1:8080 · small',
                },
                // Ollama: last (a preference; no helper is promised local).
                {
                  'key': {
                    'runtime': 'ollama',
                    'port': 11434,
                    'model': 'qwen3:30b',
                  },
                  'label': 'Ollama at 127.0.0.1:11434 · qwen3:30b',
                },
              ],
              'suggested': {
                'key': {'runtime': 'llamacpp', 'port': 8080, 'model': 'big'},
                'label': 'llama.cpp at 127.0.0.1:8080 · big',
              },
              'chosen': null,
            },
            unitName: 'fixture.service',
            onBack: () {},
            onUpdate: (values) async => updated = values,
          ),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Local helper'),
      250,
      scrollable: settingsList,
    );
    await tester.ensureVisible(find.text('Local helper'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(DropdownButtonFormField<String>),
        matching: find.text('Off'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('llama.cpp at 127.0.0.1:8080 · big (suggested)').last,
      findsOneWidget,
    );
    expect(find.text('Ollama at 127.0.0.1:11434 · qwen3:30b'), findsWidgets);
    expect(
      find.textContaining('may pass a question on to other services'),
      findsOneWidget,
    );
    expect(find.textContaining('runs under your own account'), findsOneWidget);
    expect(find.textContaining('on this PC'), findsNothing);
    await tester.tap(find.text('llama.cpp at 127.0.0.1:8080 · small').last);
    await tester.pumpAndSettle();
    expect(updated, {
      'ai_local_helper': {
        'runtime': 'llamacpp',
        'port': 8080,
        'model': 'small',
      },
    });
  });

  testWidgets('daily AI checks: off by default, switched on, checked now', (
    tester,
  ) async {
    Map<String, dynamic>? updated;
    var checked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsView(
            section: 'all',
            settings: const {
              'language': 'auto',
              'look': 'adwaita',
              'map_layers': ['agents'],
            },
            busy: false,
            tr: (key) => key,
            checkers: const [],
            mcpChecks: const {
              'servers': 3,
              'agent': 'Claude Code',
              'summary': 'daily checks off',
              'updates': [],
            },
            onCheckMcp: () => checked++,
            onBack: () {},
            onUpdate: (values) async => updated = values,
          ),
        ),
      ),
    );
    final daily = find.byKey(const ValueKey('ai-checks'));
    await tester.scrollUntilVisible(daily, 250, scrollable: settingsList);
    expect(tester.widget<SwitchListTile>(daily).value, isFalse);
    final now = find.byKey(const ValueKey('ai-checks-now'));
    await tester.scrollUntilVisible(now, 100, scrollable: settingsList);
    expect(find.text('MCP server updates: daily checks off'), findsOneWidget);
    await tester.ensureVisible(daily);
    await tester.pumpAndSettle();
    await tester.tap(daily);
    await tester.pumpAndSettle();
    expect(updated, {'ai_checks': true});
    await tester.ensureVisible(now);
    await tester.pumpAndSettle();
    await tester.tap(now);
    expect(checked, 1);
  });
}

/// The page's own list in Settings (not the Find in Settings field).
Finder get settingsList => find
    .descendant(
      of: find.byKey(const ValueKey('settings-content')),
      matching: find.byType(Scrollable),
    )
    .first;
