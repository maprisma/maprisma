import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/context_review.dart';
import 'package:maprisma/core_client.g.dart';

typedef Data = Map<String, dynamic>;

Data item(String id, {List<String> users = const ['a']}) => {
  'id': id,
  'name': id.split('~2').first,
  'agents': users,
};

Data inventory(List<Data> servers, [List<Data> skills = const []]) => {
  'agents': [
    {'command': 'a', 'name': 'Ada'},
    {'command': 'b', 'name': 'Ben'},
  ],
  'mcp': servers,
  'skills': skills,
};

Data server(String id) => {
  'server': id,
  'cache_status': 'ok',
  'tools': [
    ['read', 'Öffnen'],
  ],
  'parameters': [
    ['id'],
  ],
  'sections': [
    {'heading': 'Private config'},
  ],
};

Future<void> mount(
  WidgetTester tester,
  Future<Data> Function(String, Data) call, {
  List<String>? actions,
  double scale = 1,
}) async {
  final client = CoreClient.fromCall(call);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: ContextReview(
            client: client,
            tr: (s) => s,
            onInspect: (id) => actions?.add(id),
            onDiscover: () => actions?.add('Discover'),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> select(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const ValueKey('context-agent')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'counts metadata only and preserves exact variant and folder targets',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(620, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final calls = <String>[], actions = <String>[];
      await mount(tester, (method, params) async {
        calls.add('$method ${params.values.join()}');
        switch (method) {
          case 'connections.snapshot':
            return inventory(
              [
                item('notes'),
                item('notes~2'),
                item('other', users: ['b']),
                item('idle', users: []),
              ],
              [item('~/set')],
            );
          case 'details.mcp':
            return server(params['name']);
          case 'details.skills':
            return {
              'members': [
                {
                  'path': 'nested/pdf',
                  'description': 'books',
                  'instructions': 4096,
                  'bytes': 9216,
                },
                {'path': r'more\pdf', 'description': '—', 'instructions': null},
              ],
              'partial': true,
            };
          default:
            throw StateError(method);
        }
      }, actions: actions);
      expect(calls, ['connections.snapshot ']);
      await select(tester, 'Ada');
      expect(calls, [
        'connections.snapshot ',
        'details.mcp notes',
        'details.mcp notes~2',
        'details.skills ~/set',
      ]);
      // read + Öffnen + id is 13 bytes per server. Skills add 11 bytes.
      expect(find.text('≈ 11 tokens · Partial'), findsOneWidget);
      expect(find.text('MCP servers · ≈ 8 tokens'), findsOneWidget);
      expect(find.text('Skills · ≈ 3 tokens'), findsOneWidget);
      expect(find.text('Instruction files · 4096 B'), findsOneWidget);
      expect(
        find.textContaining('overlapping names such as notes'),
        findsNWidgets(2),
      );
      expect(
        find.textContaining('overlapping names such as pdf'),
        findsOneWidget,
      );
      expect(find.textContaining('Private config'), findsNothing);
      for (final id in ['mcp:notes~2', 'skills:~/set', 'mcp:idle']) {
        await tester.tap(find.byKey(ValueKey('context-inspect-$id')));
      }
      await tester.tap(find.text('Discover'));
      expect(actions, ['mcp:notes~2', 'skills:~/set', 'mcp:idle', 'Discover']);
    },
  );

  testWidgets(
    'no cache, failed lookup and mismatched server identity are unknown, not zero',
    (tester) async {
      await mount(tester, (method, params) async {
        if (method == 'connections.snapshot') {
          return inventory([item('x'), item('y'), item('z')]);
        }
        if (params['name'] == 'x') {
          return {'server': 'x', 'cache_status': 'unchecked'};
        }
        if (params['name'] == 'y') return server('wrong');
        throw StateError('unavailable');
      });
      await select(tester, 'Ada');
      expect(find.text('Unknown · Partial'), findsOneWidget);
      expect(find.textContaining('≈ 0'), findsNothing);
      expect(find.textContaining('Missing details.'), findsNWidgets(3));
    },
  );

  testWidgets(
    'an older scan cannot update the next agent or request more items',
    (tester) async {
      final delayed = Completer<Data>();
      final reads = <String>[];
      await mount(tester, (method, params) async {
        if (method == 'connections.snapshot') {
          return inventory([
            item('old'),
            item('skip'),
            item('new', users: ['b']),
          ]);
        }
        final id = params['name'] as String;
        reads.add(id);
        if (id == 'old') return delayed.future;
        return server(id);
      });
      await select(tester, 'Ada');
      await select(tester, 'Ben');
      delayed.complete(server('old'));
      await tester.pumpAndSettle();
      expect(reads, ['old', 'new']);
      expect(find.text('new'), findsOneWidget);
      expect(find.text('old'), findsNothing);
      expect(find.text('≈ 4 tokens'), findsOneWidget);
    },
  );

  testWidgets(
    'reads one bounded batch, allows more, refresh drops a missing agent',
    (tester) async {
      int snapshots = 0, reads = 0;
      await mount(tester, (method, params) async {
        if (method == 'connections.snapshot') {
          if (snapshots++ > 0) return {...inventory([]), 'agents': []};
          return inventory([for (int i = 0; i < 13; i++) item('item$i')]);
        }
        reads++;
        return server(params['name']);
      });
      await select(tester, 'Ada');
      expect(reads, 12);
      expect(find.text('≈ 48 tokens · Partial'), findsOneWidget);
      await tester.tap(find.textContaining('Show more'));
      await tester.pumpAndSettle();
      expect(reads, 13);
      expect(find.text('≈ 52 tokens'), findsOneWidget);
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('No matching agents are installed.'), findsOneWidget);
      expect(find.textContaining('tokens'), findsNothing);
    },
  );

  testWidgets(
    'narrow window and large text support refresh after a failed snapshot',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      int snapshots = 0;
      final actions = <String>[];
      await mount(
        tester,
        (method, params) async {
          if (snapshots++ == 0) throw StateError('Unavailable');
          return inventory([item('a long name ' * 10, users: [])]);
        },
        actions: actions,
        scale: 1.75,
      );
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      await select(tester, 'Ben');
      expect(find.textContaining('No tools or skills'), findsOneWidget);
      await tester.tap(find.text('Discover'));
      expect(actions, ['Discover']);
      expect(tester.takeException(), isNull);
    },
  );
}
