import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/agent_list_view.dart';
import 'package:maprisma/app_look.dart';
import 'package:maprisma/app_theme.dart';
import 'package:maprisma/main_tabs.dart';
import 'package:maprisma/overlay_window.dart';
import 'package:maprisma/project_git_pane.dart';
import 'package:maprisma/settings_view.dart';

import 'ai_project_center_test.dart' as page show mount, project;

String _tr(String s) => s;

void main() {
  testWidgets('switching projects clears stale _gitDiff', (tester) async {
    final p1 = {
      ...page.project(status: 'completed'),
      'id': 'p1',
      'title': 'Project One',
      'team': [
        {'agent': 'codex', 'role': 'lead', 'access': 'project-edit'},
      ],
    };
    final p2 = {
      ...page.project(status: 'completed'),
      'id': 'p2',
      'title': 'Project Two',
      'team': [
        {'agent': 'codex', 'role': 'lead', 'access': 'project-edit'},
      ],
    };
    var current = 'p1';
    await page.mount(tester, (operation, params) async {
      if (operation == 'list') {
        return {
          'projects': [p1, p2],
          'capabilities': ['board', 'git'],
        };
      }
      if (operation == 'profiles') {
        return {
          'profiles': [
            {'id': 'codex', 'name': 'Codex'},
          ],
        };
      }
      if (operation == 'get') {
        current = '${params['id']}';
        return {'project': current == 'p2' ? p2 : p1};
      }
      if (operation == 'git_diff') {
        return {
          'is_git_repo': true,
          'branch': 'main',
          'base_commit': '12345678',
          'files': [
            {
              'status': 'M',
              'path': current == 'p2' ? 'p2_file.dart' : 'p1_only.dart',
            },
          ],
          'commits_since_base': const [],
          'diff': '+p1 line\n',
        };
      }
      return {'project': current == 'p2' ? p2 : p1};
    });

    await tester.tap(find.text('Project One'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Activity'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('git-load-diff')));
    await tester.pumpAndSettle();
    expect(find.text('M  p1_only.dart'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('breadcrumb-projects')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Project Two'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Activity'));
    await tester.pumpAndSettle();
    // Stale Project One diff is cleared until loaded for Project Two.
    expect(find.text('M  p1_only.dart'), findsNothing);
    expect(find.byKey(const ValueKey('git-load-diff')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Git diff truncation shows line cap and expands on Show more', (
    tester,
  ) async {
    final rawDiff = List.generate(450, (i) => '+line $i').join('\n');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ProjectGitPanel(
              project: const {'id': 'p1'},
              diff: {
                'is_git_repo': true,
                'branch': 'main',
                'base_commit': 'abcdef12',
                'files': [
                  {'status': 'M', 'path': 'lib/a.dart'},
                ],
                'commits_since_base': const [],
                'diff': rawDiff,
              },
              loading: false,
              busy: false,
              tr: _tr,
              onRefreshDiff: () {},
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('git-toggle-diff')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('git-diff-line-cap')), findsOneWidget);
    expect(find.text('Showing 400 of 450 lines'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('git-diff-show-more')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('git-diff-show-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('git-diff-line-cap')), findsNothing);
  });

  testWidgets(
    'showProjectTextDialog disables empty confirm button and supports Ctrl+Enter',
    (tester) async {
      String? submitted;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () async {
                  submitted = await showProjectTextDialog(
                    context: context,
                    title: 'Commit',
                    label: 'Message',
                    confirmLabel: 'Commit',
                    cancelLabel: 'Cancel',
                    fieldKey: const ValueKey('msg-field'),
                    confirmKey: const ValueKey('msg-confirm'),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final btn = tester.widget<FilledButton>(
        find.byKey(const ValueKey('msg-confirm')),
      );
      expect(btn.onPressed, isNull);

      await tester.enterText(
        find.byKey(const ValueKey('msg-field')),
        'Fix diff truncation',
      );
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('msg-confirm')))
            .onPressed,
        isNotNull,
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(submitted, 'Fix diff truncation');
    },
  );

  test('appTheme uses WCAG 0.1791 luminance threshold for onPrimary', () {
    // Lime-green accent (~0.27 luminance) requires black foreground for >= 4.5:1.
    final theme = appTheme(
      Brightness.light,
      mode: 'system',
      desktop: const {
        'background': '#FFFFFF',
        'foreground': '#111111',
        'accent': '#32A852',
      },
    );
    expect(theme.colorScheme.onPrimary, Colors.black);
  });

  testWidgets('compact MainTabs shows distinct icons for attention/needsYou', (
    tester,
  ) async {
    Future<void> pumpCompact(Map<String, dynamic> summary) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MainTabs(
            selected: MainTab.map,
            summary: summary,
            compact: true,
            onSelect: (_) {},
            tr: _tr,
          ),
        ),
      ),
    );
    await pumpCompact({'running': 0, 'needs_you': 1, 'attention': 1});
    final attn = tester.widget<Icon>(
      find.byKey(const ValueKey('tab-projects-dot')),
    );
    expect(attn.icon, Icons.error_outline);

    await pumpCompact({'running': 0, 'needs_you': 2, 'attention': 0});
    final needs = tester.widget<Icon>(
      find.byKey(const ValueKey('tab-projects-dot')),
    );
    expect(needs.icon, Icons.front_hand_outlined);
    expect(
      needs.color,
      StatusColors.warnFor(tester.element(find.byType(MainTabs))),
    );
  });

  testWidgets(
    'OverlayWindow steals focus, traps Tab/Shift+Tab, and restores focus on Escape',
    (tester) async {
      final bgFocus = FocusNode();
      final firstFocus = FocusNode();
      final secondFocus = FocusNode();
      var open = false;
      late StateSetter setHostState;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                setHostState = setState;
                return Stack(
                  children: [
                    ExcludeFocus(
                      excluding: open,
                      child: ElevatedButton(
                        key: const ValueKey('bg-btn'),
                        focusNode: bgFocus,
                        onPressed: () {},
                        child: const Text('Background item'),
                      ),
                    ),
                    if (open)
                      OverlayWindow(
                        child: CallbackShortcuts(
                          bindings: {
                            const SingleActivator(
                              LogicalKeyboardKey.escape,
                            ): () =>
                                setHostState(() => open = false),
                          },
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ElevatedButton(
                                key: const ValueKey('ov-btn-1'),
                                focusNode: firstFocus,
                                onPressed: () {},
                                child: const Text('First'),
                              ),
                              ElevatedButton(
                                key: const ValueKey('ov-btn-2'),
                                focusNode: secondFocus,
                                onPressed: () {},
                                child: const Text('Second'),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );

      bgFocus.requestFocus();
      await tester.pump();
      expect(bgFocus.hasPrimaryFocus, isTrue);

      setHostState(() => open = true);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(OverlayWindow),
          matching: find.byType(BlockSemantics),
        ),
        findsAtLeastNWidgets(1),
      );
      expect(bgFocus.hasPrimaryFocus, isFalse);
      expect(firstFocus.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(secondFocus.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(firstFocus.hasPrimaryFocus, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(secondFocus.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.pump();
      expect(find.byType(OverlayWindow), findsNothing);
      expect(bgFocus.hasPrimaryFocus, isTrue);

      bgFocus.dispose();
      firstFocus.dispose();
      secondFocus.dispose();
    },
  );

  testWidgets('SettingsView places Activity log under its own heading', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsView(
            section: 'map',
            settings: const {
              'language': 'auto',
              'look': 'adwaita',
              'map_layers': ['agents'],
              'flutter_map_layout': <String, dynamic>{},
            },
            busy: false,
            tr: _tr,
            onUpdate: (_) async {},
            onBack: () {},
          ),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Activity log'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Activity log'), findsOneWidget);
  });

  testWidgets('AgentListView shows Back button when onBack is provided', (
    tester,
  ) async {
    var backed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgentListView(
            catalog: const [],
            search: '',
            selected: null,
            busy: false,
            tr: _tr,
            onSearch: (_) {},
            onSelected: (_) {},
            onBack: () => backed = true,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('agent-list-back')));
    expect(backed, isTrue);
  });
}
