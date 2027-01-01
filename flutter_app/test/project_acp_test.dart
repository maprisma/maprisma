import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/agent_details_view.dart';
import 'package:maprisma/project_board.dart';
import 'package:maprisma/project_permission_banner.dart';
import 'package:maprisma/project_start_menu.dart';

import 'ai_project_center_test.dart' as page show mount, project;

String _tr(String s) => s;

void main() {
  testWidgets(
    'ProjectPermissionBanner renders pending tool and dispatches reply buttons',
    (tester) async {
      final decisions = <(String, String)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProjectPermissionBanner(
              project: const {
                'id': 'p1',
                'pending_permission': {
                  'id': 'perm-42',
                  'tool': 'Run database migration',
                  'kind': 'execute',
                  'command': 'dart run tool/migrate.dart',
                  'paths': ['lib/db.dart'],
                },
              },
              busy: false,
              tr: _tr,
              onDecision: (id, d) => decisions.add((id, d)),
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('permission-banner')), findsOneWidget);
      expect(find.text('Permission requested'), findsOneWidget);
      expect(find.text('Run database migration'), findsOneWidget);
      expect(find.text('dart run tool/migrate.dart'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('permission-allow-once')));
      await tester.tap(find.byKey(const ValueKey('permission-allow-run')));
      await tester.tap(find.byKey(const ValueKey('permission-deny')));
      expect(decisions, [
        ('perm-42', 'allow_once'),
        ('perm-42', 'allow_for_run'),
        ('perm-42', 'deny'),
      ]);
    },
  );

  test('boardActivity labels awaiting_permission clearly', () {
    expect(boardActivity('awaiting_permission'), 'Needs permission');
  });

  testWidgets(
    'Project Center renders permission banner and Team ACP badge & transport selector',
    (tester) async {
      final calls = <(String, Map<String, dynamic>)>[];
      final proj = {
        ...page.project(status: 'running'),
        'phase': 'running',
        'pending_permission': {
          'id': 'perm-9',
          'tool': 'Shell command',
          'kind': 'execute',
          'command': 'pytest -q',
        },
        'team': [
          {'agent': 'claude', 'role': 'lead', 'access': 'project-edit'},
        ],
      };

      await page.mount(tester, (op, params) async {
        calls.add((op, Map<String, dynamic>.from(params)));
        if (op == 'list') {
          return {
            'projects': [proj],
            'capabilities': ['board', 'acp'],
          };
        }
        if (op == 'profiles') {
          return {
            'profiles': [
              {
                'id': 'claude',
                'name': 'Claude Code',
                'installed': true,
                'acp_supported': true,
                'acp_ready': true,
                'acp_project_ready': true,
                'acp_argv': ['claude-code-acp'],
                'access_modes': [
                  'read-only',
                  'project-edit',
                  'project-commands',
                ],
              },
            ],
          };
        }
        return {'project': proj};
      });

      await tester.tap(find.text('Saved project'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('permission-banner')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('permission-allow-once')));
      await tester.pumpAndSettle();
      expect(
        calls.any(
          (c) =>
              c.$1 == 'permission_reply' &&
              c.$2['permission_id'] == 'perm-9' &&
              c.$2['decision'] == 'allow_once',
        ),
        isTrue,
      );

      await tester.tap(find.widgetWithText(ChoiceChip, 'Team'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('member-acp-badge-0')), findsOneWidget);
      await tester.ensureVisible(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('transport-') &&
              (w.key! as ValueKey<String>).value.endsWith('-0-claude'),
        ),
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('transport-') &&
              (w.key! as ValueKey<String>).value.endsWith('-0-claude'),
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final ready in [true, false]) {
    testWidgets(
      'ACP detection with helper present = $ready keeps editor and project status distinct',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AgentDetailsView(
                catalog: const [
                  {
                    'command': 'gemini',
                    'name': 'Gemini CLI',
                    'version': '0.70.0',
                    'installed': true,
                  },
                ],
                selected: 'gemini',
                projectsByAgent: const {
                  'gemini': {'default': '/tmp', 'history': <Object>[]},
                },
                busy: false,
                info: {
                  'model': '',
                  'plan': '',
                  'providers': <Object>[],
                  'limits': <Object>[],
                  'acp': {
                    'supported': true,
                    'ready': ready,
                    'companion': 'bridge',
                    'argv': ['bridge'],
                    'clients': [
                      {'id': 'zed', 'name': 'Zed', 'configured': true},
                    ],
                  },
                },
                tr: _tr,
                onBack: () {},
                onStart: (_) async {},
                startMenu: ProjectStartMenuController(),
                onProjectAction: (_, _, _) async {},
              ),
            ),
          ),
        );
        expect(find.byKey(const ValueKey('agent-acp-chip')), findsOneWidget);
        expect(
          find.text(
            ready ? 'Agent software found · bridge' : 'Helper needed · bridge',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Editor links (ACP)'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Check the link in your editor.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('ACP is unavailable for managed projects'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('agent-acp-client-zed')),
          findsOneWidget,
        );
        expect(find.text('Zed (settings found)'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'Team keeps saved transport editable when acp_project_ready becomes false',
    (tester) async {
      final proj = {
        ...page.project(status: 'awaiting_review'),
        'phase': 'running',
        'team': [
          {
            'agent': 'claude',
            'role': 'lead',
            'access': 'project-edit',
            'transport': 'acp',
          },
        ],
      };
      await page.mount(tester, (op, params) async {
        if (op == 'list') {
          return {
            'projects': [proj],
            'capabilities': ['board'],
          };
        }
        if (op == 'profiles') {
          return {
            'profiles': [
              {
                'id': 'claude',
                'name': 'Claude Code',
                'installed': true,
                'acp_supported': true,
                'acp_ready': true,
                'acp_project_ready': false,
                'access_modes': ['read-only', 'project-edit'],
              },
            ],
          };
        }
        return {'project': proj};
      });
      await tester.tap(find.text('Saved project'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Team'));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.endsWith('-0-claude'),
        ),
        findsAtLeastNWidgets(1),
      );
      expect(find.text('ACP (live permissions)'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
