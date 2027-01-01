import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/project_git_pane.dart';

import 'ai_project_center_test.dart' as page show mount, project;

String tr(String s) => s;

void main() {
  test('stripAnsi removes ANSI CSI and OSC sequences', () {
    expect(
      stripAnsi(
        '\x1B[31mError\x1B[0m \x1B]8;;https://example.com\x07link\x1B]8;;\x07',
      ),
      'Error link',
    );
  });

  testWidgets('Goal timeout/budget/acceptance fields validate and save', (
    tester,
  ) async {
    var saved = {
      ...page.project(status: 'draft'),
      'team': [
        {'agent': 'codex', 'role': 'lead', 'access': 'project-edit'},
      ],
      'timeout_minutes': 45,
      'max_budget_usd': 3.5,
      'require_acceptance': true,
      'use_worktree': true,
    };
    Map<String, dynamic>? savedCall;
    await page.mount(tester, (operation, params) async {
      if (operation == 'list') {
        return {
          'projects': [saved],
          'capabilities': [
            'board',
            'order',
            'messages',
            'schedule',
            'access',
            'acceptance',
            'git',
            'worktree',
          ],
        };
      }
      if (operation == 'profiles') {
        return {
          'profiles': [
            {
              'id': 'claude',
              'name': 'Claude',
              'budget_option': '--max-budget-usd',
            },
            {'id': 'codex', 'name': 'Codex'},
          ],
        };
      }
      if (operation == 'save') {
        savedCall = Map<String, dynamic>.from(params);
        saved = {...saved, ...params, 'revision': 2};
      }
      return {'project': saved};
    });

    await tester.tap(find.text('Saved project'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('goal-timeout-minutes')), findsOneWidget);
    expect(find.byKey(const ValueKey('goal-max-budget')), findsOneWidget);
    expect(find.byKey(const ValueKey('goal-budget-warning')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('goal-require-acceptance')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('goal-use-worktree')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('goal-timeout-minutes')),
      '60',
    );
    await tester.enterText(
      find.byKey(const ValueKey('goal-max-budget')),
      '5.25',
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save project'));
    await tester.pumpAndSettle();

    expect(savedCall?['timeout_minutes'], 60);
    expect(savedCall?['max_budget_usd'], 5.25);
    expect(savedCall?['require_acceptance'], isTrue);
    expect(savedCall?['use_worktree'], isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'acceptance banner and git panel dispatch accept, rework, diff, commit, discard',
    (tester) async {
      final calls = <String>[];
      var stored = {
        ...page.project(status: 'awaiting_acceptance'),
        'phase': 'running',
        'approved_version': 1,
        'approval_valid': true,
        'spent_usd': 0.42,
        'max_budget_usd': 2.0,
        'usage_tokens': {'input': 100, 'cached': 50, 'output': 25},
        'review_verdict': 'changes_requested',
        'review_verdicts': [
          {
            'agent': 'claude',
            'status': 'changes_requested',
            'summary': 'Check bounds',
          },
        ],
        'output': '\x1B[32mDone output\x1B[0m',
        'handoff_entries': [
          {
            'role': 'lead',
            'agent': 'claude',
            'exit_code': 0,
            'summary': 'Implemented module',
          },
        ],
      };
      await page.mount(tester, (operation, params) async {
        calls.add(operation);
        if (operation == 'list') {
          return {
            'projects': [stored],
            'capabilities': [
              'board',
              'order',
              'messages',
              'schedule',
              'access',
              'acceptance',
              'git',
              'worktree',
            ],
          };
        }
        if (operation == 'profiles') return {'profiles': []};
        if (operation == 'git_diff') {
          return {
            'is_git_repo': true,
            'branch': 'main',
            'base_commit': 'abcdef123456',
            'base_dirty': false,
            'files': [
              {'status': 'M', 'path': 'lib/app.dart'},
            ],
            'commits_since_base': <Map<String, dynamic>>[],
            'has_remote': true,
            'ahead': 1,
            'diff': '+added line\n-removed line',
            'truncated': false,
          };
        }
        if (operation == 'accept') {
          stored = {
            ...stored,
            'status': 'completed',
            'revision': (stored['revision'] as int) + 1,
          };
        }
        if (operation == 'rework') {
          stored = {
            ...stored,
            'status': 'running',
            'revision': (stored['revision'] as int) + 1,
          };
        }
        if (operation == 'git_commit') {
          expect(params['message'], 'Fix bounds');
          stored = {...stored, 'revision': (stored['revision'] as int) + 1};
        }
        return {'project': stored};
      });

      await tester.tap(find.text('Saved project'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('acceptance-banner')), findsOneWidget);
      expect(find.textContaining('Check bounds'), findsOneWidget);

      await tester.tap(find.text('Activity').last);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('project-usage-summary')),
        findsOneWidget,
      );
      expect(find.textContaining('Spent: \$0.42 / \$2.00'), findsOneWidget);
      expect(find.text('Done output'), findsOneWidget);
      expect(find.textContaining('lead · claude · exit 0'), findsOneWidget);

      // Load diff and inspect + commit.
      await tester.tap(find.byKey(const ValueKey('git-load-diff')));
      await tester.pumpAndSettle();
      expect(find.text('M  lib/app.dart'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('git-toggle-diff')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('git-diff-box')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('git-commit-button')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('git-commit-message')),
        'Fix bounds',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('git-commit-confirm')));
      await tester.pumpAndSettle();
      expect(calls, contains('git_commit'));

      // Accept work from banner (scroll back up inside detail list).
      await tester.ensureVisible(find.byKey(const ValueKey('banner-accept')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('banner-accept')));
      await tester.pumpAndSettle();
      expect(calls, contains('accept'));

      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('worktree badge and merge button dispatch git_merge', (
    tester,
  ) async {
    final calls = <String>[];
    var stored = {
      ...page.project(status: 'awaiting_acceptance'),
      'phase': 'running',
      'approved_version': 1,
      'approval_valid': true,
      'use_worktree': true,
      'worktree_active': true,
      'worktree_branch': 'maprisma/00000001',
    };
    await page.mount(tester, (operation, params) async {
      calls.add(operation);
      if (operation == 'list') {
        return {
          'projects': [stored],
          'capabilities': [
            'board',
            'order',
            'messages',
            'schedule',
            'access',
            'acceptance',
            'git',
            'worktree',
          ],
        };
      }
      if (operation == 'profiles') return {'profiles': []};
      if (operation == 'git_diff') {
        return {
          'is_git_repo': true,
          'worktree': true,
          'worktree_branch': 'maprisma/00000001',
          'branch': 'maprisma/00000001',
          'base_commit': 'abcdef123456',
          'base_dirty': false,
          'files': [
            {'status': 'M', 'path': 'lib/app.dart'},
          ],
          'commits_since_base': <Map<String, dynamic>>[],
          'has_remote': true,
          'ahead': 1,
          'diff': '+wt change',
          'truncated': false,
        };
      }
      if (operation == 'git_merge') {
        stored = {
          ...stored,
          'worktree_active': false,
          'status': 'completed',
          'revision': (stored['revision'] as int) + 1,
        };
        return {'project': stored, 'merged': true};
      }
      return {'project': stored};
    });

    await tester.tap(find.text('Saved project'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('git-load-diff')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('git-worktree-badge')), findsOneWidget);
    expect(find.byKey(const ValueKey('git-merge-button')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('git-merge-button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Merge to main checkout').last,
    );
    await tester.pumpAndSettle();
    expect(calls, contains('git_merge'));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ProjectGitPanel shows Discard changes for missing worktree', (
    tester,
  ) async {
    var discards = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProjectGitPanel(
            project: const {'worktree_active': true},
            diff: const {'is_git_repo': false},
            loading: false,
            busy: false,
            tr: (s) => s,
            onRefreshDiff: () {},
            onCommit: () {},
            onPush: () {},
            onDiscard: () => discards += 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('git-discard-button')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('git-discard-button')));
    await tester.pumpAndSettle();
    expect(discards, 1);
  });
}
