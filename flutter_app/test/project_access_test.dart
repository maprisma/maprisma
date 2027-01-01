import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/ai_project_center.dart';
import 'package:maprisma/app_look.dart';
import 'package:maprisma/project_access.dart';
import 'package:maprisma/project_agent_hint.dart';

Map<String, bool> facts(List<String> on) => {
  for (final fact in [
    'edit',
    'shell',
    'network',
    'outside_project',
    'git_commit',
    'git_push',
  ])
    fact: on.contains(fact),
};

/// A Codex-like profile: Edit files can't commit, Edit + commands can, push
/// only with Allow push.
Map<String, dynamic> profile() => {
  'id': 'test-agent',
  'name': 'Test agent',
  'installed': true,
  'access_modes': ['read-only', 'project-edit', 'project-commands'],
  'capabilities': {
    'read-only': facts([]),
    'project-edit': facts(['edit', 'shell']),
    'project-commands': facts([
      'edit',
      'shell',
      'outside_project',
      'git_commit',
    ]),
    'project-commands-push': facts([
      'edit',
      'shell',
      'network',
      'outside_project',
      'git_commit',
      'git_push',
    ]),
  },
};

final gaps = [
  {
    'need': 'commit',
    'members': ['test-agent'],
    'suggest_access': 'project-commands',
    'needs_allow_push': false,
  },
  {
    'need': 'push',
    'members': ['test-agent'],
    'suggest_access': 'project-commands',
    'needs_allow_push': true,
  },
];

Map<String, dynamic> saved({
  String access = 'project-edit',
  List<Map<String, dynamic>>? accessGaps,
  bool allowPush = false,
}) => {
  'id': 'project-1',
  'title': 'Saved project',
  'brief': 'Change it, commit and push.',
  'path': '/tmp/project',
  'team': [
    {
      'agent': 'test-agent',
      'role': 'lead',
      'instructions': '',
      'access': access,
    },
  ],
  'plan': 'Change it, commit and push.',
  'status': 'awaiting_review',
  'revision': 1,
  'plan_version': 1,
  'approved_version': null,
  'events': <Object>[],
  'allow_push': allowPush,
  'needs': ['edit', 'commit', 'push'],
  'needs_source': 'keywords',
  'access_gaps': accessGaps ?? gaps,
  'not_done': <Object>[],
  'partial': false,
};

Future<void> mount(
  WidgetTester tester,
  Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) call,
) async {
  await tester.binding.setSurfaceSize(const Size(1100, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AiProjectCenterPage(onCall: call, tr: (s) => s, onBack: () {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Saved project'));
  await tester.pumpAndSettle();
}

void main() {
  test('a new member never gets Edit + commands on its own', () {
    expect(
      defaultAccess(['read-only', 'project-edit', 'project-commands']),
      'project-edit',
    );
    expect(defaultAccess(['read-only']), 'read-only');
    expect(defaultAccess(null), 'project-edit');
  });

  test('capabilities follow Allow push only where the profile has it', () {
    expect(capabilitiesAt(profile(), 'project-commands')!['git_push'], isFalse);
    expect(
      capabilitiesAt(
        profile(),
        'project-commands',
        allowPush: true,
      )!['git_push'],
      isTrue,
    );
    expect(capabilitiesAt({'id': 'old'}, 'project-edit'), isNull);
    expect(
      capabilityLine(facts(['edit', 'shell', 'git_commit']), (s) => s),
      "Can: Edit files, Run commands, Commit with git · Can't: "
      'Install outside the project, Push with git, Use the network',
    );
  });

  test('the change button says what it really changes', () {
    final lead = [
      {'agent': 'test-agent', 'role': 'lead', 'access': 'project-edit'},
    ];
    expect(suggestLabel(gaps, lead), 'Use Edit + commands and Allow push');
    expect(suggestLabel([gaps.first], lead), 'Use Edit + commands');
    final commands = [
      {'agent': 'test-agent', 'role': 'lead', 'access': 'project-commands'},
    ];
    expect(suggestLabel([gaps.last], commands), 'Turn on Allow push');
    expect(
      suggestLabel(
        [
          {
            'need': 'edit',
            'members': ['test-agent'],
            'suggest_access': 'project-edit',
            'needs_allow_push': false,
          },
        ],
        [
          {'agent': 'test-agent', 'role': 'lead', 'access': 'read-only'},
        ],
      ),
      'Use Edit project files',
    );
    expect(suggestLabel([], lead), isNull);
    expect(needLabel('build'), 'Build the project');
  });

  test('the shield names what Edit + commands allows', () {
    final abilities = AgentAbilities.of(
      profile(),
      access: 'project-commands',
      tr: (s) => s,
    );
    expect(abilities.here, 'In this team: edits files and runs commands');
    expect(abilities.can, containsAll(['Run commands', 'Commit with git']));
    expect(abilities.cannot, contains('Push with git'));
    final pushing = AgentAbilities.of(
      profile(),
      access: 'project-commands',
      tr: (s) => s,
      allowPush: true,
    );
    expect(pushing.can, contains('Push with git'));
  });

  testWidgets('steps left to the user read per kind', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProjectStepsLeft(
            project: {
              'partial': true,
              'not_done': [
                {'kind': 'agent', 'agent': 'test-agent', 'text': 'cargo test'},
                {'kind': 'denied', 'agent': 'test-agent', 'text': 'marker'},
                {'kind': 'gap', 'need': 'push', 'text': 'push'},
              ],
            },
            tr: (s) => s,
            agentName: (id) => 'Test agent',
          ),
        ),
      ),
    );
    expect(find.text('Done, steps left to you'), findsOneWidget);
    expect(find.text('• Test agent: cargo test'), findsOneWidget);
    expect(
      find.text(
        '• Test agent stopped at a command it may not run; the rest of its work was not done.',
      ),
      findsOneWidget,
    );
    expect(
      find.text("• Push (the team's access doesn't allow it)"),
      findsOneWidget,
    );
  });

  testWidgets('the access menu offers Edit + commands with its risk note', (
    tester,
  ) async {
    await mount(tester, (operation, params) async {
      if (operation == 'list') {
        return {
          'projects': [saved(access: 'project-commands', accessGaps: [])],
        };
      }
      if (operation == 'profiles') {
        return {
          'profiles': [profile()],
        };
      }
      return {'project': saved(access: 'project-commands', accessGaps: [])};
    });
    await tester.tap(find.text('Team'));
    await tester.pumpAndSettle();
    expect(find.text('Edit + commands'), findsOneWidget);
    expect(find.textContaining('Higher risk'), findsOneWidget);
    expect(find.textContaining('Commit with git'), findsWidgets);
    expect(find.byKey(const ValueKey('allow-push')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a setup proposal with Edit + commands shows its risk note', (
    tester,
  ) async {
    final proposed = {
      ...saved(accessGaps: []),
      'setup_proposal': {
        'target': 'run',
        'team': [
          {'agent': 'test-agent', 'role': 'lead', 'access': 'project-commands'},
        ],
        'rationale': 'It has to run the tests.',
      },
    };
    await mount(tester, (operation, params) async {
      if (operation == 'list') {
        return {
          'projects': [proposed],
        };
      }
      if (operation == 'profiles') {
        return {
          'profiles': [profile()],
        };
      }
      return {'project': proposed};
    });
    await tester.tap(find.widgetWithText(ChoiceChip, 'Setup'));
    await tester.pumpAndSettle();
    expect(find.text('Proposed AI setup'), findsOneWidget);
    expect(find.text('Effective permissions: Edit + commands'), findsOneWidget);
    expect(find.textContaining('Higher risk'), findsOneWidget);
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.ancestor(
                of: find.textContaining('Higher risk'),
                matching: find.byType(Row),
              ),
              matching: find.byIcon(Icons.warning_amber),
            ),
          )
          .color,
      StatusColors.warnFor(tester.element(find.textContaining('Higher risk'))),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Approve with gaps asks first; Leave these to me approves with accept_gaps',
    (tester) async {
      Map<String, dynamic>? reviewed;
      await mount(tester, (operation, params) async {
        if (operation == 'list') {
          return {
            'projects': [saved()],
          };
        }
        if (operation == 'profiles') {
          return {
            'profiles': [profile()],
          };
        }
        if (operation == 'review') reviewed = {...params};
        return {'project': saved()};
      });
      expect(find.byKey(const ValueKey('access-gaps')), findsOneWidget);
      expect(find.text("This team can't: Commit, Push"), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Approve plan'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gap-choice-accept')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('gap-choice-accept')));
      await tester.pumpAndSettle();
      expect(reviewed, containsPair('accept_gaps', true));
      reviewed = null;
      await tester.tap(find.byKey(const ValueKey('access-gaps-leave')));
      await tester.pumpAndSettle();
      expect(reviewed, containsPair('accept_gaps', true));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Use Edit + commands saves the raised access and Allow push', (
    tester,
  ) async {
    Map<String, dynamic>? stored;
    await mount(tester, (operation, params) async {
      if (operation == 'list') {
        return {
          'projects': [saved()],
        };
      }
      if (operation == 'profiles') {
        return {
          'profiles': [profile()],
        };
      }
      if (operation == 'save') {
        stored = {...params};
        return {
          'project': saved(
            access: 'project-commands',
            accessGaps: [],
            allowPush: true,
          ),
        };
      }
      return {'project': saved()};
    });
    await tester.tap(find.byKey(const ValueKey('access-gaps-use')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save project'));
    await tester.pumpAndSettle();
    expect(stored?['allow_push'], isTrue);
    expect((stored?['team'] as List).single['access'], 'project-commands');
    expect(find.byKey(const ValueKey('access-gaps')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'effective_capabilities from the project view overrides static profile facts',
    (tester) async {
      final worktreeProject = {
        ...saved(access: 'project-commands', accessGaps: []),
        'effective_capabilities': {
          'test-agent': {
            'read-only': {
              'edit': false,
              'shell': false,
              'network': false,
              'outside_project': false,
              'git_commit': false,
              'git_push': false,
            },
            'project-edit': {
              'edit': true,
              'shell': false,
              'network': false,
              'outside_project': false,
              'git_commit': false,
              'git_push': false,
            },
            'project-commands': {
              'edit': true,
              'shell': true,
              'network': false,
              'outside_project': false,
              'git_commit': false,
              'git_push': false,
            },
          },
        },
      };
      await mount(tester, (operation, params) async {
        if (operation == 'list') {
          return {
            'projects': [worktreeProject],
          };
        }
        if (operation == 'profiles') {
          return {
            'profiles': [profile()],
          };
        }
        return {'project': worktreeProject};
      });
      await tester.tap(find.text('Team'));
      await tester.pumpAndSettle();
      final factsText = tester
          .widget<Text>(find.byKey(const ValueKey('access-facts-0')))
          .data!;
      expect(
        factsText,
        contains("Can't: Install outside the project, Commit with git"),
      );
      final tooltip = tester
          .widget<Tooltip>(
            find.ancestor(
              of: find.byKey(const ValueKey('agent-ability-hint')),
              matching: find.byType(Tooltip),
            ),
          )
          .message!;
      expect(tooltip, contains('✗ Commit with git'));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
