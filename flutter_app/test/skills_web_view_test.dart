import 'package:maprisma/skills_web_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('search, fetch, choose the folder and agents, preview', (
    tester,
  ) async {
    final calls = <(String, Map)>[];
    final previews = <Map<String, dynamic>>[];
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SkillsWebView(
              busy: false,
              tr: (key) => key,
              run: (method, params) async {
                calls.add((method, params));
                if (method == 'skills.web_search') {
                  return {
                    'skills': [
                      {
                        'name': 'pdf',
                        'skill_id': 'pdf',
                        'repo': 'anthropics/skills',
                        'installs': 12,
                      },
                    ],
                  };
                }
                return {
                  'fetched': 'f1',
                  'name': 'pdf',
                  'repo': 'anthropics/skills',
                  'skill_id': 'pdf',
                  'description': 'Reads PDFs.',
                  'files': ['SKILL.md', 'scripts/run.py'],
                  'scripts': ['scripts/run.py'],
                  'instructions': 'Read text and generate a table.',
                  'readers': {
                    '~/.agents/skills': ['claude'],
                  },
                  'targets': ['~/.agents/skills', '~/my-skills'],
                  'agents': [
                    {
                      'command': 'claude',
                      'name': 'Claude Code',
                      'settings_list': false,
                    },
                    {'command': 'pi', 'name': 'Pi', 'settings_list': true},
                  ],
                };
              },
              onPreview: (params) async => previews.add(params),
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('skills-web-search')),
      'pdf',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(calls.single.$2, {'query': 'pdf'});
    await tester.tap(find.byKey(const ValueKey('skill-anthropics/skills/pdf')));
    await tester.pumpAndSettle();
    expect(calls, hasLength(1));
    expect(find.text('Review installation'), findsNothing);
    await tester.tap(find.text('Download for review'));
    await tester.pumpAndSettle();
    expect(calls.last.$1, 'skills.web_fetch');
    expect(calls.last.$2, {
      'repo': 'anthropics/skills',
      'skill_id': 'pdf',
      'name': 'pdf',
    });
    expect(find.text('Reads PDFs.'), findsOneWidget);
    expect(find.textContaining('scripts/run.py'), findsOneWidget);
    expect(find.text('Files: 2'), findsOneWidget);
    expect(find.text('Read text and generate a table.'), findsOneWidget);
    expect(find.text('Used by · Claude Code'), findsOneWidget);
    expect(find.text('Claude Code'), findsNothing);
    await tester.tap(find.text('Pi'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('skills-web-into')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('~/my-skills').last);
    await tester.pumpAndSettle();
    expect(find.text('Used by · Claude Code'), findsNothing);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
    await tester.tap(find.text('Pi'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Review installation'));
    await tester.pump();
    expect(previews.single, {
      'fetched': 'f1',
      'folder': '~/my-skills',
      'agents': ['pi'],
    });
  });

  testWidgets('Discover details stay local and allow an explicit retry', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(340, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SkillsWebView(
              initialSkill: const {
                'name': 'pdf',
                'skill_id': 'pdf',
                'repo': 'a/b',
              },
              busy: false,
              tr: (key) => key,
              run: (method, params) async {
                calls++;
                if (calls == 1) throw StateError('offline');
                return {
                  'instructions': 'Only part of this',
                  'instructions_truncated': true,
                  'files': ['SKILL.md'],
                  'scripts': [],
                  'agents': [],
                  'targets': [
                    '~/very-long-skill-directory/in/a/very-long-folder',
                  ],
                };
              },
              onPreview: (params) async =>
                  fail('No preview without a user action'),
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    expect(calls, 0);
    expect(find.text('github.com/a/b · pdf'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    for (final n in [1, 2]) {
      await tester.tap(find.byKey(const ValueKey('skills-web-download')));
      await tester.pumpAndSettle();
      expect(calls, n);
      if (n == 1) {
        expect(find.textContaining('Download failed'), findsOneWidget);
      }
    }
    expect(find.textContaining('instructions are incomplete'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('audits require a click and do not stage a skill', (
    tester,
  ) async {
    final calls = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SkillsWebView(
              initialSkill: const {
                'name': 'PDF help',
                'skill_id': 'pdf',
                'repo': 'a/b',
              },
              busy: false,
              tr: (key) => key,
              run: (method, params) async {
                calls.add(method);
                expect(params, {'repo': 'a/b', 'skill_id': 'pdf'});
                if (calls.length == 1) throw StateError('offline');
                return {
                  'audits': [
                    {
                      'provider': 'First',
                      'date': '2026-12-31',
                      'status': 'warn',
                      'summary': 'Runs scripts',
                    },
                    {
                      'provider': 'Second',
                      'date': '',
                      'status': 'pass',
                      'summary': 'No alerts',
                    },
                  ],
                };
              },
              onPreview: (params) async =>
                  fail('No preview without a user action'),
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    expect(calls, isEmpty);
    expect(find.textContaining('different version'), findsOneWidget);
    final check = find.byKey(const ValueKey('skills-web-audits'));
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(find.textContaining('No audit results available'), findsOneWidget);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(calls, ['skills.web_audit', 'skills.web_audit']);
    expect(find.text('First · 2026-12-31'), findsOneWidget);
    expect(find.text('Runs scripts'), findsOneWidget);
    expect(find.text('Review recommended'), findsOneWidget);
    expect(find.text('Passed'), findsOneWidget);
    expect(find.text('Download for review'), findsOneWidget);
    expect(find.text('Review installation'), findsNothing);
  });

  testWidgets('nothing found says so', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SkillsWebView(
            busy: false,
            tr: (key) => key,
            run: (method, params) async => {'skills': []},
            onPreview: (params) async {},
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('skills-web-search')),
      'nothing',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('No skill found.'), findsOneWidget);
  });
}
