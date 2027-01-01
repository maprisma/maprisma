import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/discover_view.dart';

const field = ValueKey('discover-search');
const online = ValueKey('discover-online');

void main() {
  late List<(String, DiscoverData)> calls;
  setUp(() => calls = []);
  Future<void> mount(
    WidgetTester tester, {
    DiscoverRequest? run,
    DiscoverPreview? preview,
    Set<String> editorAgents = const {},
    double width = 1180,
    Map<String, dynamic> strings = const {},
    double scale = 1,
    Map<String, dynamic> data = const {},
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 880));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<bool> reject(DiscoverData params) async => false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: DiscoverView(
              data: data,
              editorAgents: editorAgents,
              tr: (s) => strings[s] as String? ?? s,
              busy: false,
              call: (method, params) async {
                calls.add((method, params));
                if (method == 'found.list') return {'items': []};
                if (method == 'details.mcp') {
                  return {
                    'server': params['name'],
                    'title': 'Saved server',
                    'intro': 'Local',
                    'text': 'Confined',
                    'sections': [],
                    'missing': '',
                  };
                }
                throw StateError(method);
              },
              run: (method, params) async {
                calls.add((method, params));
                if (run == null) throw StateError(method);
                return run(method, params);
              },
              onAgent: (_) {},
              onFound: () {},
              onPreview: preview ?? reject,
              onAuthorPreview: reject,
              onSkillPreview: reject,
              onCatalogPreview: reject,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final code in ['de', 'en', 'es', 'fr', 'it', 'nl', 'pl', 'pt']) {
    testWidgets('the invoice example finds only Filesystem in $code', (
      tester,
    ) async {
      final strings =
          jsonDecode(File('assets/translations/$code.json').readAsStringSync())
              as Map<String, dynamic>;
      await mount(tester, strings: strings);
      final example = (strings['invoices'] as String).toLowerCase();
      await tester.enterText(find.byKey(field), example);
      await tester.pumpAndSettle();
      expect(find.text('Filesystem'), findsOneWidget);
      expect(find.text('Time'), findsNothing);
      expect(find.byType(Card), findsOneWidget);
      expect(calls.map((c) => c.$1), ['found.list', 'found.list']);
    });
  }

  testWidgets('partial names and saved paths still match, saved items first', (
    tester,
  ) async {
    await mount(
      tester,
      data: {
        'mcp': [
          {
            'name': 'Accounts',
            'id': 'accounts',
            'target': '/records/myinvoices',
            'agents': [],
          },
        ],
      },
    );
    await tester.enterText(find.byKey(field), 'invoi');
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Accounts')).dy,
      lessThan(tester.getTopLeft(find.text('Filesystem')).dy),
    );
  });

  testWidgets('same skill in two repositories can be selected independently', (
    tester,
  ) async {
    const repos = ['demo/first', 'demo/second'];
    await mount(
      tester,
      width: 600,
      run: (method, params) async => method == 'skills.web_search'
          ? {
              'skills': [
                for (final repo in repos)
                  {'name': 'PDF', 'repo': repo, 'skill_id': 'pdf'},
              ],
            }
          : {'servers': []},
    );
    await tester.enterText(find.byKey(field), 'pdf');
    await tester.pump();
    await tester.tap(find.byKey(online));
    await tester.pumpAndSettle();
    for (final repo in repos) {
      final item = find.byKey(ValueKey('result-online/skills/$repo/pdf'));
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.text('github.com/$repo · pdf'), findsOneWidget);
      await tester.tap(find.text('Results'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a task finds a bundled tool offline, online setup is explicit', (
    tester,
  ) async {
    await mount(tester);
    await tester.enterText(find.byKey(field), 'find invoices');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filesystem'));
    await tester.pumpAndSettle();
    expect(find.textContaining('invoice 2041'), findsOneWidget);
    expect(calls.map((c) => c.$1), ['found.list', 'found.list']);
    await tester.tap(find.text('Check setup online'));
    await tester.pumpAndSettle();
    expect(calls.last.$1, 'mcp.catalog');
    expect(calls.last.$2, isEmpty);
    expect(find.textContaining('Could not load'), findsOneWidget);
    await tester.tap(find.text('Results'));
    await tester.pumpAndSettle();
    expect(find.text('find invoices'), findsOneWidget);
  });

  testWidgets('narrow window and large type keep search and back', (
    tester,
  ) async {
    await mount(tester, width: 332, scale: 1.55);
    await tester.enterText(find.byKey(field), 'invoices');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Filesystem'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filesystem'));
    await tester.pumpAndSettle();
    expect(find.byKey(field), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(Focus.of(tester.element(find.text('Results'))).hasFocus, isTrue);
    await tester.tap(find.text('Results'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('discover-search')))
          .controller!
          .text,
      'invoices',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('partial registry failure keeps skills and downloads nothing', (
    tester,
  ) async {
    await mount(
      tester,
      run: (m, p) async {
        if (m == 'mcp.search') throw StateError('unavailable');
        return {
          'skills': [
            {'name': 'Bills', 'skill_id': 'bills', 'repo': 'example/finance'},
          ],
        };
      },
    );
    await tester.enterText(find.byKey(field), 'bills');
    await tester.pump();
    await tester.tap(find.byKey(online));
    await tester.pumpAndSettle();
    expect(find.text('Search failed: MCP registry'), findsOneWidget);
    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    expect(find.text('Download for review'), findsOneWidget);
    expect(calls.skip(2).map((c) => c.$1), ['mcp.search', 'skills.web_search']);
    expect(calls.skip(2).map((c) => c.$2['query']), ['bills', 'bills']);
  });

  testWidgets('a stale response cannot replace newer local results', (
    tester,
  ) async {
    final delayed = Completer<DiscoverData>();
    await mount(tester, run: (m, p) => delayed.future);
    await tester.enterText(find.byKey(field), 'old');
    await tester.pump();
    await tester.tap(find.byKey(online));
    await tester.pump();
    await tester.enterText(find.byKey(field), 'invoices');
    delayed.complete({
      'skills': [
        {'name': 'old skill', 'skill_id': 'old', 'repo': 'example/old'},
      ],
    });
    await tester.pumpAndSettle();
    expect(find.text('old skill'), findsNothing);
    expect(find.text('Filesystem'), findsOneWidget);
  });

  testWidgets(
    'same-name server opens by identity and cancelled review retains details',
    (tester) async {
      final previews = <DiscoverData>[];
      await mount(
        tester,
        data: {
          'agents': [
            {'name': 'Example', 'command': 'example', 'mcp': true},
          ],
          'mcp': [
            for (final id in ['docs', 'docs~2'])
              {
                'name': 'docs',
                'id': id,
                'target': 'test-$id',
                'agents': ['example'],
              },
          ],
        },
        preview: (params) async {
          previews.add(params);
          return false;
        },
      );
      await tester.tap(find.text('test-docs~2'));
      await tester.pumpAndSettle();
      expect(calls.last.$1, 'details.mcp');
      expect(calls.last.$2, {'name': 'docs~2'});
      await tester.tap(find.text('Manage access'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Example'));
      await tester.pumpAndSettle();
      expect(previews.single, {
        'kind': 'mcp',
        'command': 'example',
        'item': 'docs~2',
        'remove': true,
      });
      expect(find.text('Manage access'), findsOneWidget);
    },
  );

  testWidgets('only agents with ACP support appear as editor links', (
    tester,
  ) async {
    await mount(
      tester,
      editorAgents: {'agent:first'},
      data: {
        'agents': [
          {'name': 'First agent', 'command': 'first'},
          {'name': 'Second agent', 'command': 'second'},
        ],
      },
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Editor links · ACP'));
    await tester.pumpAndSettle();
    expect(find.text('First agent'), findsOneWidget);
    expect(find.text('Second agent'), findsNothing);
    expect(find.byKey(online), findsNothing);
  });
  testWidgets(
    'connected filter separates saved tools from active connections',
    (tester) async {
      await mount(
        tester,
        data: {
          'mcp': [
            {
              'name': 'Attached',
              'id': 'a',
              'target': 'a',
              'agents': ['agent'],
            },
            {'name': 'Available', 'id': 'b', 'target': 'b', 'agents': []},
          ],
        },
      );
      await tester.tap(find.byKey(const ValueKey('discover-source-All')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connected').last);
      await tester.pumpAndSettle();
      expect(find.text('Attached'), findsOneWidget);
      expect(find.text('Available'), findsNothing);
      expect(find.text('Filesystem'), findsNothing);
      expect(calls.map((c) => c.$1), ['found.list', 'found.list']);
    },
  );
}
