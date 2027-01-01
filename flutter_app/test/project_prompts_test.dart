import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/project_prompts.dart';

import 'ai_project_center_test.dart' show mount, project;

class _Backend {
  bool enabled = true, conflict = false;
  Map<String, dynamic>? record;
  List<Map<String, dynamic>> saved = [];
  int revision = 0;
  final calls = <String>[];
  final writes = <Map<String, dynamic>>[];

  Future<Map<String, dynamic>> call(
    String op,
    Map<String, dynamic> args,
  ) async {
    calls.add(op);
    if (op == 'list') {
      return {
        'projects': [?record],
        'capabilities': ['board', if (enabled) 'prompts'],
      };
    }
    if (op == 'profiles') return {'profiles': []};
    if (op == 'get') return {'project': record};
    if (op != 'prompts_list') {
      expect(op, anyOf('prompts_save', 'prompts_delete'));
      writes.add(args);
      expect(args['revision'], revision++);
      if (conflict) {
        conflict = false;
        throw StateError('stale revision');
      }
      final copy = {...args}..remove('revision');
      saved.removeWhere((p) => p['id'] == args['id']);
      if (op == 'prompts_save') saved.add({'id': 'p$revision', ...copy});
    }
    return {'prompts': saved, 'revision': revision};
  }
}

Finder get _goal => find.widgetWithText(TextField, 'Project goal');
TextEditingController _controller(WidgetTester t) =>
    t.widget<TextField>(_goal).controller!;
Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _new(WidgetTester t, _Backend backend) async {
  await mount(t, backend.call);
  await _tap(t, find.byKey(const ValueKey('board-new')));
}

void main() {
  testWidgets(
    'large text keeps prompt management reachable in a short desktop window',
    (t) async {
      await t.binding.setSurfaceSize(const Size(855, 465));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final backend = _Backend()
        ..saved = [
          {'id': 'one', 'title': 'Notes', 'text': 'hello', 'pinned': true},
        ];
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: ProjectPrompts(
                call: backend.call,
                tr: (s) => s,
                goal: const TextEditingValue(text: 'goal'),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await _tap(t, find.text('Manage prompts'));
      await _tap(t, find.byTooltip('Edit'));
      expect(find.text('Prompt title'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a running project cannot use or save prompts and keeps Pause in view',
    (t) async {
      final backend = _Backend()
        ..record = {
          ...project(status: 'running'),
          'activity': 'running',
          'run_id': 'r',
          'phase': 'running',
        };
      await mount(t, backend.call);
      await _tap(t, find.byKey(const ValueKey('card-open')));
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, 'Use prompt'))
            .onPressed,
        isNull,
      );
      expect(
        t
            .widget<TextButton>(
              find.widgetWithText(TextButton, 'Save as prompt'),
            )
            .onPressed,
        isNull,
      );
      expect(
        find.widgetWithText(FilledButton, 'Pause project'),
        findsOneWidget,
      );
      expect(backend.calls, isNot(contains('prompts_list')));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('review opens the plan and never approves from Goal', (t) async {
    final backend = _Backend()
      ..record = {
        ...project(status: 'awaiting_review'),
        'activity': 'needs_review',
      };
    await mount(t, backend.call);
    await _tap(t, find.byKey(const ValueKey('card-open')));
    await _tap(t, find.widgetWithText(FilledButton, 'Review plan'));
    expect(find.widgetWithText(FilledButton, 'Approve plan'), findsOneWidget);
    expect(backend.calls, isNot(contains('review')));
  });

  test('UTF-8 budget includes both sides of the caret and never truncates', () {
    final value = TextEditingValue(
      text: 'ab',
      selection: const TextSelection.collapsed(offset: 1),
    );
    expect(insertProjectPrompt(value, '🌐' * 4096), isNull);
    expect(
      insertProjectPrompt(value, '🌐' * 4096, replace: true)?.text,
      '🌐' * 4096,
    );
    expect(insertProjectPrompt(value, '🌐' * 4097, replace: true), isNull);
    expect(insertProjectPrompt(value, '\n🌐\n')?.text, 'a\n🌐\nb');
  });

  testWidgets('legacy backend does not expose prompt actions', (t) async {
    final backend = _Backend()..enabled = false;
    await _new(t, backend);
    expect(find.text('Use prompt'), findsNothing);
    expect(find.text('Save as prompt'), findsNothing);
    expect(backend.calls, isNot(contains('prompts_list')));
  });

  testWidgets(
    'board shortcut previews, searches and inserts a starter with no AI calls',
    (t) async {
      final backend = _Backend();
      await mount(t, backend.call);
      await t.binding.setSurfaceSize(const Size(855, 465));
      await t.pumpAndSettle();
      await _tap(t, find.byKey(const ValueKey('board-new-menu')));
      await _tap(t, find.text('Use prompt'));
      expect(find.text('Examples'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(find.textContaining('Investigate [problem]'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('prompt-search')),
        'dependencies',
      );
      await t.pump();
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(_controller(t).text, startsWith('Plan [feature]'));
      expect(
        backend.calls,
        everyElement(isIn(['list', 'profiles', 'prompts_list'])),
      );
    },
  );

  testWidgets(
    'cancel preserves a draft, insert uses its cursor, replace has undo',
    (t) async {
      final backend = _Backend()
        ..saved = [
          {'id': 'one', 'title': 'Notes', 'text': 'x\ny', 'pinned': true},
        ];
      await _new(t, backend);
      final c = _controller(t);
      c.value = const TextEditingValue(
        text: 'AB',
        selection: TextSelection.collapsed(offset: 1),
      );
      await t.pump();
      await _tap(t, find.text('Use prompt'));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(c.text, 'AB');
      await _tap(t, find.text('Use prompt'));
      await _tap(t, find.text('Insert into goal'));
      expect(c.text, 'Ax\nyB');
      expect(c.selection.extentOffset, 4);
      await _tap(t, find.text('Use prompt'));
      await _tap(t, find.text('Replace goal'));
      expect(c.text, 'x\ny');
      await _tap(t, find.text('Undo'));
      expect(c.text, 'Ax\nyB');
      expect(backend.writes, isEmpty);
    },
  );

  testWidgets(
    'save only selected text and retry after conflict without losing edits',
    (t) async {
      final backend = _Backend()..conflict = true;
      await _new(t, backend);
      final c = _controller(t);
      c.value = const TextEditingValue(
        text: 'aKEEP\nTHISb',
        selection: TextSelection(baseOffset: 1, extentOffset: 10),
      );
      await t.pump();
      await _tap(t, find.text('Save as prompt'));
      await t.enterText(
        find.widgetWithText(TextField, 'Prompt title'),
        'My template',
      );
      await _tap(t, find.text('Save a copy'));
      expect(
        find.textContaining('Could not save your changes.'),
        findsOneWidget,
      );
      expect(find.text('My template'), findsOneWidget);
      expect(find.text('KEEP\nTHIS'), findsOneWidget);
      expect(c.text, 'aKEEP\nTHISb');
      await _tap(t, find.text('Save a copy'));
      expect(backend.writes.last, {
        'revision': 1,
        'title': 'My template',
        'text': 'KEEP\nTHIS',
        'pinned': false,
      });
      expect(find.text('Prompt saved.'), findsOneWidget);
      expect(c.text, 'aKEEP\nTHISb');
    },
  );

  testWidgets('manage prompt copies independently of the current goal', (
    t,
  ) async {
    final backend = _Backend();
    await _new(t, backend);
    await t.enterText(_goal, 'Existing work');
    await _tap(t, find.text('Use prompt'));
    await _tap(t, find.text('Manage prompts'));
    await _tap(t, find.byTooltip('Save a copy'));
    await t.enterText(find.widgetWithText(TextField, 'Prompt title'), 'Task');
    await _tap(t, find.text('Save a copy'));
    expect(backend.saved.single['title'], 'Task');
    await _tap(t, find.byTooltip('Pin'));
    expect(backend.saved.single['pinned'], isTrue);
    await _tap(t, find.byTooltip('Edit'));
    await t.enterText(find.widgetWithText(TextField, 'Prompt text'), 'Revised');
    await _tap(t, find.text('Save changes'));
    await _tap(t, find.byTooltip('Duplicate'));
    await _tap(t, find.text('Save a copy'));
    expect(backend.saved.length, 2);
    await _tap(t, find.byTooltip('Delete'));
    expect(backend.saved.length, 1);
    await _tap(t, find.text('Undo'));
    expect(backend.saved.length, 2);
    expect(backend.saved.last['text'], 'Revised');
    await _tap(t, find.text('Cancel'));
    expect(_controller(t).text, 'Existing work');
  });

  for (final status in ['ready', 'paused']) {
    testWidgets(
      '$status goal offers a new draft and keeps the original untouched',
      (t) async {
        final backend = _Backend()
          ..record = {
            ...project(status: status),
            'activity': 'paused',
            'approved_version': status == 'ready' ? 1 : null,
          };
        await mount(t, backend.call);
        await _tap(t, find.byKey(const ValueKey('card-open')));
        await _tap(t, find.text('Use prompt'));
        await _tap(t, find.text('Start a new draft'));
        await _tap(t, find.text('Cancel'));
        expect(_controller(t).text, 'Build a useful project');
        await _tap(t, find.text('Use prompt'));
        await _tap(t, find.text('Start a new draft'));
        await _tap(t, find.text('Insert into goal'));
        expect(_controller(t).text, startsWith('Review the changes'));
        expect(backend.record!['brief'], 'Build a useful project');
        expect(backend.writes, isEmpty);
        expect(find.text('Save project'), findsOneWidget);
      },
    );
  }
}
