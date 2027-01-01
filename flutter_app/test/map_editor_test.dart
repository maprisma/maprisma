import 'dart:convert';
import 'dart:io';

import 'package:maprisma/map_layout.dart' show withAgentLinks;
import 'package:maprisma/agent_action_dialog.dart';
import 'package:maprisma/agent_map.dart';
import 'package:maprisma/agent_usage.dart';
import 'package:maprisma/backend.dart';
import 'package:maprisma/connections_view.dart' show ConnectionReview;
import 'package:maprisma/map_editor.dart';
import 'package:maprisma/map_zoom.dart';
import 'package:maprisma/map_groups.dart';
import 'package:maprisma/map_legend.dart';
import 'package:maprisma/map_lights.dart';
import 'package:maprisma/map_smart_card.dart';
import 'package:maprisma/task_card.dart' show TaskReview;
import 'package:maprisma/window_popup.dart' show popupSize;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'map_layout_test.dart' show fixtureGraph;

class _FakeSmartTransport implements ServiceTransport {
  _FakeSmartTransport(this.onCall);
  final Future<Map<String, dynamic>> Function(
    String method,
    Map<String, dynamic> params,
  )
  onCall;

  @override
  bool get isConnected => true;

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic> params = const {},
  ]) => onCall(method, params);

  @override
  void dispose() {}

  @override
  Future<void> shutdown() async {}
}

Future<void> mount(
  WidgetTester tester, {
  required List<Map<String, dynamic>> edits,
  Map<String, dynamic>? graph,
  Map<String, dynamic>? saved,
  ValueChanged<Map<String, dynamic>>? onLayout,
  ValueChanged<Map<String, dynamic>>? onOpen,
  bool active = false,
  bool reduced = false,
  String mode = 'all',
  Set<String>? selection,
  bool smartCards = false,
  List<Map<String, dynamic>> smartHelpers = const [
    {'command': 'local-helper', 'name': 'Local helper', 'local': true},
  ],
  SmartStatusData? smartStatus,
  (int, String)? smartStatusTarget,
  CoreClient? client,
  ValueChanged<Map<String, dynamic>>? onSmartApplied,
  TransformationController? controller,
  Size size = const Size(1500, 1000),
  void Function(String kind, String target)? onAdd,
  void Function(BuildContext, String, Map<String, dynamic>)? onMissing,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final g = graph ?? fixtureGraph(active: active);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: reduced),
        child: Scaffold(
          body: MapEditor(
            graph: g,
            onOpen: onOpen,
            saved: saved ?? {},
            onLayout: onLayout,
            onEdit: (e) async {
              edits.add(e);
            },
            onMissing: onMissing,
            tr: (s) => s,
            animate: mode,
            selection: selection,
            smartCards: smartCards,
            smartHelpers: smartHelpers,
            smartStatus: smartStatus,
            smartStatusTarget: smartStatusTarget,
            client: client,
            onSmartApplied: onSmartApplied,
            controller: controller,
            onAdd: onAdd,
            groups: smartCards
                ? MapGroup.fromGraph(g, const [
                    'MCP servers and skills',
                    'Agents',
                    'Providers',
                    'Models',
                  ])
                : null,
          ),
        ),
      ),
    ),
  );
  // The initial fit is applied once the viewport has been laid out.
  await tester.pump();
}

void main() {
  tearDown(() => smartHelperChosen.value = null);
  testWidgets('connecting a server: Review sends its agent', (tester) async {
    final calls = <String, Map<String, dynamic>>{};
    final client = CoreClient(
      _FakeSmartTransport((method, params) async {
        calls[method] = params;
        if (method == 'map.smart_ask') return {'task': 'ask'};
        if (method == 'map.smart_plan') {
          return {
            'plan': 'plan-1',
            'files': const [],
            'links_add': const [],
            'links_remove': const [],
          };
        }
        return {
          'state': 'done',
          'result': {
            'status': 'proposal',
            'proposal': 'p',
            'candidates': [
              {
                'id': 'c1',
                'kind': 'mcp_connect',
                'agents': ['codex'],
                'title': 'pdfcraft',
                'subtitle': 'Codex',
                'fit': 'ok',
                'size': 0,
              },
            ],
          },
        };
      }),
    );
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapSmartCard(
            column: 'mcp',
            title: 'MCP',
            open: true,
            enabled: true,
            onToggle: () {},
            tr: (s) => s,
            client: client,
            helpers: const [
              {'command': 'claude', 'name': 'Claude Code', 'local': false},
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'connect pdfcraft to codex');
    await tester.tap(find.byKey(const ValueKey('smart-send')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
    await tester.pump();
    await tester.pump();
    expect(calls['map.smart_plan']?['agents'], ['codex']);
    expect(find.byType(ConnectionReview), findsOneWidget);
  });

  testWidgets('after a web answer the button hands the prompt to the app', (
    tester,
  ) async {
    final plans = <Map<String, dynamic>>[];
    final client = CoreClient(
      _FakeSmartTransport((method, params) async {
        if (method == 'map.smart_ask') return {'task': 'ask'};
        if (method == 'map.smart_review') {
          return {'preview': 'x', 'name': 'Claude Code', 'prompt': 'do it'};
        }
        return {
          'state': 'done',
          'result': {
            'status': 'redirect',
            'instead': {'hint': 'Download it.', 'column': null},
            'helper': 'claude',
            'proposal': 'p',
            'candidates': [
              {'id': 'task', 'kind': 'agent_task', 'title': 'claude'},
            ],
          },
        };
      }),
    );
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapSmartCard(
            column: 'mcp',
            title: 'MCP',
            open: true,
            enabled: true,
            onToggle: () {},
            tr: (s) => s,
            client: client,
            onTask: plans.add,
            helpers: const [
              {'command': 'claude', 'name': 'Claude Code', 'local': false},
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'update craft');
    await tester.tap(find.byKey(const ValueKey('smart-send')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Do it with Claude Code…'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('smart-do-it')));
    await tester.pump();
    await tester.pump();
    expect(plans.single['prompt'], 'do it');
  });

  testWidgets('a provider step opens the app page for it', (tester) async {
    final chosen = <String>[];
    var closed = false;
    final client = CoreClient(
      _FakeSmartTransport((method, params) async {
        if (method == 'map.smart_ask') return {'task': 'ask'};
        return {
          'state': 'done',
          'result': {
            'status': 'proposal',
            'proposal': 'p',
            'candidates': [
              {
                'id': 'c1',
                'kind': 'provider_action',
                'title': 'Ollama',
                'subtitle': 'install',
                'fit': 'ok',
                'size': 0,
                'key': 'ollama',
                'step': 'install',
              },
            ],
          },
        };
      }),
    );
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapSmartCard(
            column: 'providers',
            title: 'Providers',
            open: true,
            enabled: true,
            onToggle: () => closed = true,
            tr: (s) => s,
            client: client,
            onProvider: (step, key, name) => chosen.add('$step $key $name'),
            helpers: const [
              {'command': 'claude', 'name': 'Claude Code', 'local': false},
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'install ollama');
    await tester.tap(find.byKey(const ValueKey('smart-send')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
    await tester.pump();
    expect(chosen, ['install ollama Ollama']);
    expect(closed, isTrue);
  });

  testWidgets('an agent action: normal review, then the terminal result', (
    tester,
  ) async {
    final applied = <Map<String, dynamic>>[];
    var closed = false;
    final client = CoreClient(
      _FakeSmartTransport((method, params) async {
        if (method == 'map.smart_ask') return {'task': 'ask'};
        if (method == 'map.smart_review') {
          return {
            'preview': 'p1',
            'runnable': true,
            'action': 'update',
            'name': 'Codex',
            'commands': const ['codex update'],
            'data': const [],
            'note': '',
            'url': '',
          };
        }
        if (method == 'map.smart_run') {
          return {'session': 's1', 'command': 'codex', 'path': '/x'};
        }
        return {
          'state': 'done',
          'result': {
            'status': 'proposal',
            'proposal': 'p',
            'candidates': [
              {
                'id': 'c1',
                'kind': 'agent_action',
                'title': 'Codex',
                'subtitle': 'update',
                'fit': 'ok',
                'size': 0,
              },
            ],
          },
        };
      }),
    );
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapSmartCard(
            column: 'agents',
            title: 'Agents',
            open: true,
            enabled: true,
            onToggle: () => closed = true,
            tr: (s) => s,
            client: client,
            onApplied: applied.add,
            helpers: const [
              {'command': 'claude', 'name': 'Claude Code', 'local': false},
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'update codex');
    await tester.tap(find.byKey(const ValueKey('smart-send')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
    await tester.pump();
    await tester.pump();
    final review = tester.widget<AgentActionReview>(
      find.byType(AgentActionReview),
    );
    review.onConfirm();
    await tester.pump();
    await tester.pump();
    expect(applied.single['session'], 's1');
    expect(closed, isTrue);
  });

  testWidgets('a folder move: preview task, review, run, then closed', (
    tester,
  ) async {
    final calls = <String>[];
    final applied = <Map<String, dynamic>>[];
    var closed = false;
    final client = CoreClient(
      _FakeSmartTransport((method, params) async {
        calls.add(method);
        if (method == 'map.smart_ask') return {'task': 'ask'};
        if (method == 'map.smart_review') return {'task': 'plan'};
        if (method == 'map.smart_run') return {'task': 'run'};
        return switch (params['task']) {
          'ask' => {
            'state': 'done',
            'result': {
              'status': 'proposal',
              'proposal': 'p',
              'candidates': [
                {
                  'id': 'c1',
                  'kind': 'model_move',
                  'title': 'Models',
                  'subtitle': '→ Data',
                  'fit': 'ok',
                  'size': 0,
                },
              ],
            },
          },
          'plan' => {
            'state': 'done',
            'result': {
              'notes': ['Moves 2 GB'],
              'files': const [],
            },
          },
          _ => {
            'state': 'done',
            'result': {'ok': true, 'move_undo': 'u'},
          },
        };
      }),
    );
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapSmartCard(
            column: 'models',
            title: 'Models',
            open: true,
            enabled: true,
            onToggle: () => closed = true,
            tr: (s) => s,
            client: client,
            onApplied: applied.add,
            helpers: const [
              {'command': 'claude', 'name': 'Claude Code', 'local': false},
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'move my models to Data');
    await tester.tap(find.byKey(const ValueKey('smart-send')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Moves 2 GB'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('smart-move-confirm')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(calls, contains('map.smart_run'));
    expect(applied.single['move_undo'], 'u');
    expect(closed, isTrue);
  });

  testWidgets('the legend explains the marks', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MapLegendButton(tr: (s) => s)),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('map-legend')));
    await tester.pumpAndSettle();
    expect(find.text('What the marks mean'), findsOneWidget);
    expect(find.byKey(const ValueKey('agent-battery')), findsNWidgets(4));
    // The defaults: yellow from 75 % used, red from 90 % (a tenth left is red).
    expect(find.text('Yellow: 25 % or less is left.'), findsOneWidget);
    expect(find.text('Red: 10 % or less is left.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the legend's levels are those of Settings › Costs", (
    tester,
  ) async {
    expect(warnPercents({'warn_yellow': 60, 'warn_red': 95}), (60, 95));
    expect(warnPercents({'warn_yellow': 90, 'warn_red': 80}), (75, 90));
    expect(warnPercents(const {}), (75, 90));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapLegendButton(
            tr: (s) => s,
            levels: warnPercents({'warn_yellow': 60, 'warn_red': 95}),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('map-legend')));
    await tester.pumpAndSettle();
    expect(find.text('Yellow: 40 % or less is left.'), findsOneWidget);
    expect(find.text('Red: 5 % or less is left.'), findsOneWidget);
    expect(find.byKey(const ValueKey('agent-battery-stale')), findsOneWidget);
  });

  testWidgets('MCP: proposal, agents and fields, then the normal review', (
    tester,
  ) async {
    final calls = <String, Map<String, dynamic>>{};
    final client = CoreClient(
      _FakeSmartTransport((method, params) async {
        calls[method] = params;
        return switch (method) {
          'map.smart_ask' => {'task': 't'},
          'tasks.status' => {
            'state': 'done',
            'result': {
              'status': 'proposal',
              'summary': 'One fits',
              'proposal': 'p',
              'agents': [
                {'command': 'claude', 'name': 'Claude Code'},
                {'command': 'codex', 'name': 'Codex'},
              ],
              'candidates': [
                {
                  'id': 'c1',
                  'kind': 'mcp_add',
                  'title': 'GitHub',
                  'subtitle': 'io.github/gh',
                  'reason': 'official',
                  'fit': 'ok',
                  'size': 0,
                  'agents': ['claude'],
                  'needs': [
                    {
                      'name': 'TOKEN',
                      'description': 'A token',
                      'secret': true,
                      'value': '',
                      'hint': '',
                    },
                  ],
                },
              ],
            },
          },
          'map.smart_plan' => {
            'plan': 'plan-1',
            'files': const [],
            'links_add': const [],
            'links_remove': const [],
          },
          _ => const <String, dynamic>{},
        };
      }),
    );
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapSmartCard(
            column: 'mcp',
            title: 'MCP servers and skills',
            open: true,
            enabled: true,
            onToggle: () {},
            tr: (s) => s,
            client: client,
            helpers: const [
              {'command': 'claude', 'name': 'Claude Code', 'local': false},
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'a github server');
    await tester.tap(find.byKey(const ValueKey('smart-send')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
    await tester.pump();
    final review = find.byKey(const ValueKey('smart-mcp-review'));
    expect(tester.widget<FilledButton>(review).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('smart-mcp-need-TOKEN')),
      's3cret',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('smart-mcp-agent-codex')),
    );
    await tester.tap(find.byKey(const ValueKey('smart-mcp-agent-codex')));
    await tester.pump();
    await tester.ensureVisible(review);
    await tester.pump();
    expect(tester.widget<FilledButton>(review).onPressed, isNotNull);
    await tester.tap(review);
    await tester.pump();
    await tester.pump();
    expect(calls['map.smart_plan'], {
      'proposal': 'p',
      'candidate': 'c1',
      'agents': ['claude', 'codex'],
      'values': {'TOKEN': 's3cret'},
    });
    expect(find.byType(ConnectionReview), findsOneWidget);
  });

  testWidgets('a column without a helper yet says so before anyone types', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapSmartCard(
            column: 'agents',
            takesRequests: false,
            title: 'Agents',
            open: true,
            enabled: true,
            onToggle: () {},
            tr: (s) => s,
            helpers: const [
              {'command': 'claude', 'name': 'Claude Code', 'local': false},
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(
      find.text('This column does not take requests yet.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'drawing from a box emits one reviewed edit, invalid drop does nothing',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      await mount(tester, edits: edits);
      await tester.dragFrom(
        tester.getCenter(find.text('agent:a')),
        tester.getCenter(find.text('runtime:r')) -
            tester.getCenter(find.text('agent:a')),
      );
      await tester.pump();
      expect(edits.single['source'], 'agent:a');
      expect(edits.single['target'], 'runtime:r');
      edits.clear();
      await tester.dragFrom(
        tester.getCenter(find.text('agent:a')),
        const Offset(0, 146),
      );
      await tester.pump();
      expect(edits, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('a refused drop says why in a short note', (tester) async {
    final edits = <Map<String, dynamic>>[];
    await mount(tester, edits: edits);
    // agent:b has no line to runtime:r, which serves model:r:n.
    await tester.dragFrom(
      tester.getCenter(find.text('agent:b')),
      tester.getCenter(find.text('model:r:n')) -
          tester.getCenter(find.text('agent:b')),
    );
    await tester.pump();
    expect(edits, isEmpty);
    expect(
      find.text('Connect agent:b to runtime:r first, then choose this model.'),
      findsOneWidget,
    );
    // Two agents cannot be joined by a line.
    await tester.dragFrom(
      tester.getCenter(find.text('agent:a')),
      tester.getCenter(find.text('agent:b')) -
          tester.getCenter(find.text('agent:a')),
    );
    await tester.pump();
    expect(edits, isEmpty);
    expect(find.text('These two boxes cannot be connected.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('a missing model does not ask for an existing provider link', (
    tester,
  ) async {
    final edits = <Map<String, dynamic>>[];
    final graph = fixtureGraph();
    final model = (graph['nodes'] as List)
        .cast<Map<String, dynamic>>()
        .where((node) => node['id'] == 'model:r:m')
        .single;
    model['status'] = 'missing';
    await mount(tester, edits: edits, graph: graph);
    await tester.dragFrom(
      tester.getCenter(find.text('agent:a')),
      tester.getCenter(find.text('model:r:m')) -
          tester.getCenter(find.text('agent:a')),
    );
    await tester.pump();
    expect(edits, isEmpty);
    expect(find.text('This model is no longer on this PC.'), findsOneWidget);
    expect(
      find.text('Connect agent:a to runtime:r first, then choose this model.'),
      findsNothing,
    );
  });
  testWidgets('an online provider not its own says why (review 063 F1)', (
    tester,
  ) async {
    final edits = <Map<String, dynamic>>[];
    final graph = fixtureGraph();
    final nodes = [
      for (final n in graph['nodes'] as List) Map<String, dynamic>.from(n),
    ];
    graph['nodes'] = nodes;
    nodes.firstWhere((n) => n['id'] == 'agent:a')
      ..['own_provider'] = 'cloud:openai'
      ..['own_login'] = true;
    nodes.firstWhere((n) => n['id'] == 'agent:b')['own_provider'] =
        'cloud:xai'; // with no sign-in the app can start (round 2 #16)
    nodes.addAll([
      for (final id in ['cloud:openai', 'cloud:google', 'cloud:xai'])
        {'id': id, 'kind': 'cloud', 'column': 2, 'label': id, 'detail': ''},
    ]);
    graph['edges'] = [
      ...graph['edges'] as List,
      {'source': 'agent:b', 'target': 'cloud:google', 'kind': 'offer'},
    ];
    await mount(tester, edits: edits, graph: graph);
    Future<void> draw(String from, String to) async {
      await tester.dragFrom(
        tester.getCenter(find.text(from)),
        tester.getCenter(find.text(to)) - tester.getCenter(find.text(from)),
      );
      await tester.pump();
    }

    await draw('agent:a', 'cloud:google');
    expect(edits, isEmpty);
    expect(find.text('agent:a cannot use cloud:google.'), findsOneWidget);
    await draw('agent:b', 'cloud:google');
    expect(edits, isEmpty);
    expect(
      find.text(
        'To switch agent:b to cloud:google, draw the line to one of its models.',
      ),
      findsOneWidget,
    );
    await draw('agent:b', 'cloud:xai');
    expect(edits, isEmpty);
    expect(
      find.text('This agent has no sign-in that the app can start.'),
      findsOneWidget,
    );
    // Its own provider: the edit (a sign-in) goes ahead.
    await draw('agent:a', 'cloud:openai');
    expect(edits.single['target'], 'cloud:openai');
    expect(tester.takeException(), isNull);
  });
  testWidgets('a working agent that calls another one keeps the map (0.13.0)', (
    tester,
  ) async {
    // The graph as the app hands it over: decoded JSON plus withAgentLinks.
    final graph =
        (jsonDecode(
                  jsonEncode({
                    ...fixtureGraph(active: true),
                    'activity': {
                      'a': {
                        'working': true,
                        'uses': ['b'],
                      },
                      'b': {'working': true},
                    },
                    'edges': [
                      ...fixtureGraph(active: true)['edges'] as List,
                      {
                        'source': 'agent:b',
                        'target': 'runtime:s',
                        'kind': 'uses',
                        'active': true,
                        'activity': 'agent',
                      },
                    ],
                  }),
                )
                as Map)
            .cast<String, dynamic>();
    await mount(tester, edits: [], graph: withAgentLinks(graph));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.text('agent:b'), findsOneWidget);
  });
  test('the column counts what is on, not what only stays known', () {
    final groups = MapGroup.fromGraph(
      {
        'nodes': [
          {'id': 'mcp:a', 'column': 0},
          {'id': 'mcp:b', 'column': 0, 'dim': true},
        ],
      },
      ['MCP servers and skills'],
    );
    expect(groups.single.count, 1);
  });

  testWidgets('the card header filters to what is used, and back', (
    tester,
  ) async {
    final layouts = <Map<String, dynamic>>[];
    await mount(tester, edits: [], onLayout: layouts.add);
    final toggle = find.byWidgetPredicate(
      (w) =>
          w is IconButton &&
          w.key is ValueKey<String> &&
          (w.key as ValueKey<String>).value.startsWith('card-used-only-'),
    );
    expect(toggle, findsWidgets);
    await tester.tap(toggle.first);
    await tester.pumpAndSettle();
    expect(layouts.last['used_only'], hasLength(1));
    await tester.tap(toggle.first);
    await tester.pumpAndSettle();
    expect(layouts.last['used_only'], isEmpty);
  });

  testWidgets('moving a model line onto a missing model says it is gone', (
    tester,
  ) async {
    final edits = <Map<String, dynamic>>[];
    final graph = fixtureGraph();
    (graph['nodes'] as List).cast<Map<String, dynamic>>().singleWhere(
      (node) => node['id'] == 'model:r:n',
    )['status'] = 'missing';
    await mount(tester, edits: edits, graph: graph);
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();
    // agent:a's line to model:r:m: the hook nearest that model.
    final model = tester.getCenter(find.text('model:r:m'));
    final hook =
        find
            .byTooltip(
              'Move this connection to another compatible box, or to empty space to disconnect.',
            )
            .evaluate()
            .map((e) => tester.getCenter(find.byWidget(e.widget)))
            .toList()
          ..sort(
            (a, b) => (a - model).distance.compareTo((b - model).distance),
          );
    await tester.dragFrom(
      hook.first,
      tester.getCenter(find.text('model:r:n')) - hook.first,
    );
    await tester.pump();
    expect(edits, isEmpty);
    expect(find.text('This model is no longer on this PC.'), findsOneWidget);
    expect(
      find.text('Only a model from runtime:r can replace this one.'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('a line that is not ours has no hook and says why', (
    tester,
  ) async {
    final edits = <Map<String, dynamic>>[];
    final graph = fixtureGraph();
    await mount(tester, edits: edits);
    final hooks = find.byTooltip(
      'Move this connection to another compatible box, or to empty space to disconnect.',
    );
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();
    final count = hooks.evaluate().length;
    final onLine = tester.getCenter(hooks.first);
    await tester.pumpWidget(const SizedBox());
    for (final edge in (graph['edges'] as List).cast<Map>()) {
      edge['fixed'] = 'through a folder it reads';
    }
    await mount(tester, edits: edits, graph: graph);
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();
    expect(count, greaterThan(0));
    expect(hooks, findsNothing);
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();
    await tester.tapAt(onLine);
    await tester.pumpAndSettle();
    expect(edits.single['fixed'], isNotNull);
  });
  testWidgets('an add card ends the MCP and model folder cards', (
    tester,
  ) async {
    final added = <(String, String)>[];
    await mount(tester, edits: [], onAdd: (k, t) => added.add((k, t)));
    expect(find.byKey(const ValueKey('card-add-0:mcp:')), findsOneWidget);
    expect(find.text('Add MCP server'), findsOneWidget);
    expect(find.text('Add model'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('card-add-1:agent:')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('card-add-3:model:')));
    await tester.tap(find.byKey(const ValueKey('card-add-3:model:local')));
    await tester.tap(find.byKey(const ValueKey('card-add-0:mcp:')));
    await tester.pump();
    expect(added, [('model', 'r'), ('model', 's'), ('mcp', '')]);
    // Without a handler there is nothing to tap.
    await tester.pumpWidget(const SizedBox());
    await mount(tester, edits: []);
    expect(find.byKey(const ValueKey('card-add-0:mcp:')), findsNothing);
  });
  testWidgets('a program to install ends the Agents card, with its menu', (
    tester,
  ) async {
    final asked = <(String, String)>[];
    final graph = {
      ...fixtureGraph(),
      'missing': [
        {'command': 'codex', 'name': 'Codex', 'addon': 'agent-codex'},
      ],
    };
    await mount(
      tester,
      edits: [],
      graph: graph,
      onMissing: (_, action, item) =>
          asked.add((action, item['addon'] as String)),
    );
    final card = find.byKey(const ValueKey('card-missing-codex'));
    expect(card, findsOneWidget);
    expect(find.text('Codex · Not installed'), findsOneWidget);
    await tester.tap(find.text('Codex · Not installed'));
    await tester.pump();
    for (final item in ['Add-on…', 'Switch off', 'Install {0}…']) {
      await tester.tap(
        find.descendant(of: card, matching: find.byTooltip('Actions')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.replaceAll('{0}', 'Codex')).last);
      await tester.pumpAndSettle();
    }
    expect(asked, [
      ('install', 'agent-codex'),
      ('details', 'agent-codex'),
      ('off', 'agent-codex'),
      ('install', 'agent-codex'),
    ]);
    // Without a handler there is nothing to tap.
    await tester.pumpWidget(const SizedBox());
    await mount(tester, edits: [], graph: graph);
    expect(card, findsNothing);
  });
  testWidgets('map menus keep Details and Connect without setup shortcuts', (
    tester,
  ) async {
    final edits = <Map<String, dynamic>>[];
    final opened = <String>[];
    await mount(
      tester,
      edits: edits,
      onOpen: (n) => opened.add(n['id'] as String),
    );
    Future<void> open(String id) async {
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('map-node-$id')),
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final id in ['agent:a', 'runtime:r', 'agent:b']) {
      await open(id);
      expect(find.text('Diagnostics'), findsNothing);
      expect(find.text('Tuning'), findsNothing);
      expect(find.text('Connect'), findsOneWidget);
      await tester.tap(find.text('Details'));
      await tester.pumpAndSettle();
    }
    expect(opened, ['agent:a', 'runtime:r', 'agent:b']);
    expect(edits, isEmpty);
  });

  testWidgets('a secondary click on a local connection leaves it alone', (
    tester,
  ) async {
    final edits = <Map<String, dynamic>>[];
    final graph = fixtureGraph();
    (graph['edges'] as List).removeWhere((e) => e['kind'] == 'default');
    await mount(tester, edits: edits, graph: graph);
    final hooks = find.byTooltip(
      'Move this connection to another compatible box, or to empty space to disconnect.',
    );
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();
    final onLine = tester.getCenter(hooks.first);
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();
    await tester.tapAt(onLine, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(edits, isEmpty);
    expect(hooks, findsNothing);
  });
  testWidgets('a click on a line shows its hook; empty space hides it', (
    tester,
  ) async {
    await mount(tester, edits: []);
    final hooks = find.byTooltip(
      'Move this connection to another compatible box, or to empty space to disconnect.',
    );
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();
    final onLine = tester.getCenter(hooks.first);
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();
    expect(hooks, findsNothing);
    await tester.tapAt(onLine);
    await tester.pumpAndSettle();
    expect(hooks, findsOneWidget);
    await tester.tapAt(onLine + const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(hooks, findsNothing);

    // Drawing from a box ends the click; the line's own hook can be dragged.
    await tester.tapAt(onLine);
    await tester.pumpAndSettle();
    final edits = find.text('agent:a');
    final gesture = await tester.startGesture(tester.getCenter(edits));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(hooks, findsNothing);
    await gesture.up();
    await tester.pumpAndSettle();
  });
  testWidgets(
    'selected line hook removes on empty and Escape cancels keyboard move',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      await mount(tester, edits: edits);
      await tester.tap(find.text('agent:a'));
      await tester.pumpAndSettle();
      final hooks = find.byTooltip(
        'Move this connection to another compatible box, or to empty space to disconnect.',
      );
      // Its provider line only: its model hangs off the provider (r → m).
      expect(hooks, findsOneWidget);
      await tester.drag(hooks.first, const Offset(0, 300));
      await tester.pump();
      expect(edits.single['target'], isNull);
      expect(edits.single['edge']['kind'], 'uses');
      edits.clear();
      await tester.tap(hooks.first);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('Disconnect'), findsNothing);
      expect(edits, isEmpty);
    },
  );
  testWidgets('a column border drags its width; a double click restores it', (
    tester,
  ) async {
    final saved = <Map<String, dynamic>>[];
    await mount(tester, edits: [], onLayout: saved.add);
    final edge = find.byKey(const ValueKey('column-edge-agents-right'));
    await tester.drag(edge, const Offset(40, 0));
    await tester.pumpAndSettle();
    final widths = saved.last['column_widths'] as Map;
    expect(widths.keys, ['agents']);
    expect(widths['agents'], greaterThan(266));
    await tester.tap(edge);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(edge);
    await tester.pumpAndSettle();
    expect(saved.last['column_widths'], isEmpty);
  });

  testWidgets(
    'Show faded lines off: a selection draws only its own lines, no faded ones',
    (tester) async {
      Future<int> pathsWithSelection(Map<String, dynamic> saved) async {
        // agent:b's own line has nothing to do with agent:a's selection.
        final graph = fixtureGraph();
        (graph['edges'] as List).add({
          'source': 'agent:b',
          'target': 'runtime:s',
          'kind': 'uses',
        });
        await tester.pumpWidget(const SizedBox()); // a fresh map, no selection
        await mount(tester, edits: [], saved: saved, graph: graph);
        await tester.tap(find.text('agent:a'));
        await tester.pumpAndSettle();
        final map = tester.renderObject(
          find.byWidgetPredicate(
            (w) =>
                w is CustomPaint &&
                w.painter.runtimeType.toString() == '_MapPaint',
          ),
        );
        var paths = 0;
        expect(
          map,
          paints..everything((method, args) {
            if (method == #drawPath) paths++;
            return true;
          }),
        );
        return paths;
      }

      final faded = await pathsWithSelection({});
      final hidden = await pathsWithSelection({'dim_lines': false});
      expect(hidden, greaterThan(0));
      expect(hidden, lessThan(faded));
    },
  );

  testWidgets('a selection grays out the rest, but not what is pinned', (
    tester,
  ) async {
    await mount(tester, edits: []);
    double shade(String label) => tester
        .widget<Opacity>(
          find
              .ancestor(of: find.text(label), matching: find.byType(Opacity))
              .first,
        )
        .opacity;
    await tester.tap(find.byKey(const ValueKey('pin-agent:b')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();
    expect(shade('agent:a'), 1);
    expect(shade('agent:b'), 1);
    // A selected box stands out from what is merely lit.
    double outline(String label) =>
        ((tester
                        .widget<Card>(
                          find
                              .ancestor(
                                of: find.text(label),
                                matching: find.byType(Card),
                              )
                              .first,
                        )
                        .shape
                    as RoundedRectangleBorder)
                .side)
            .width;
    expect(outline('agent:a'), 3);
    expect(outline('agent:b'), 1);

    // A provider lights its model in use, not models merely in its folder.
    await tester.tap(find.byKey(const ValueKey('pin-agent:b')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('runtime:r'));
    await tester.pumpAndSettle();
    expect(shade('model:r:m'), 1);
    expect(shade('model:r:n'), lessThan(1));
    await tester.tap(find.text('runtime:r'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pin-agent:b')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('agent:a'));
    await tester.pumpAndSettle();

    // A pin lights itself, not its neighbours.
    await tester.tap(find.byKey(const ValueKey('pin-agent:b')));
    await tester.tap(find.byKey(const ValueKey('pin-agent:a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('agent:b'));
    await tester.pumpAndSettle();
    expect(shade('agent:a'), 1);
    expect(shade('runtime:r'), lessThan(1));
    // A faded box still hides the lines passing under it.
    final faded = find.byKey(const ValueKey('box-backing-runtime:r'));
    expect(tester.widget<Card>(faded).color?.a, 1);
    expect(
      find.descendant(
        of: find.ancestor(of: faded, matching: find.byType(Stack)).first,
        matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1),
      ),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1),
      findsWidgets,
    );
    // A second click ends it, and a pin keeps its light.
    await tester.tap(find.text('agent:b'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1),
      findsNothing,
    );
    await tester.tap(find.text('agent:b'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1),
      findsWidgets,
    );

    // A click on empty map ends the selection.
    final board = tester.getTopLeft(find.byType(InteractiveViewer));
    await tester.tapAt(board + const Offset(6, 600));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((w) => w is Opacity && w.opacity < 1),
      findsNothing,
    );
  });

  testWidgets(
    'fold and keyboard reorder save only layout; pin survives remount',
    (tester) async {
      final edits = <Map<String, dynamic>>[], saved = <Map<String, dynamic>>[];
      await mount(tester, edits: edits, onLayout: saved.add);
      await tester.tap(find.byKey(const ValueKey('pin-agent:a')));
      await tester.pumpAndSettle();
      expect(saved.last['pins'], ['agent:a']);
      expect(edits, isEmpty);
      await tester.tap(find.byTooltip('Collapse').first);
      await tester.pumpAndSettle();
      expect(saved.last['collapsed'], isNotEmpty);
      expect(edits, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'a working agent shares the line clock and pulses without lines',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      final dot = find.byKey(const ValueKey('working-agent:a'));
      final paint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is AgentPulsePainter,
      );
      AgentPulsePainter pulse() =>
          tester.widget<CustomPaint>(paint).painter as AgentPulsePainter;
      Map<String, dynamic> graph(bool lines) => {
        ...fixtureGraph(active: lines),
        'activity': {
          'a': {'working': true},
          'b': {'working': false},
        },
        if (!lines) 'edges': [],
      };
      await mount(tester, edits: edits, graph: graph(true));
      expect(dot, findsOneWidget);
      expect(find.byKey(const ValueKey('working-agent:b')), findsNothing);
      final layer = tester.widget<MapLightLayer>(find.byType(MapLightLayer));
      final clock = layer.clock as MapLightClock;
      expect(pulse().clock, same(clock));
      final paths = MapLightTiles(layer.layout, layer.mode);
      expect(
        paths.curves.map((c) => c.edge['kind']),
        containsAll(['uses', 'serves']),
      );
      paths.dispose();
      await mount(tester, edits: edits, graph: graph(false));
      expect(find.byType(MapLightLayer), findsNothing);
      expect(pulse().clock, same(clock));
      final initial = clock.value;
      await tester.pump(const Duration(milliseconds: 125));
      expect(clock.value, isNot(initial));
      await mount(tester, edits: edits);
      expect(dot, findsNothing);
      expect(clock.enabled, isFalse);
      await mount(tester, edits: edits, graph: graph(true), reduced: true);
      expect(pulse().clock, isNull);
      expect(clock.enabled, isFalse);
      await mount(tester, edits: edits, graph: graph(true), mode: 'off');
      expect(dot, findsNothing);
      expect(find.byType(MapLightLayer), findsNothing);
      expect(clock.enabled, isFalse);
    },
  );
  testWidgets(
    'lights stop with reduced motion, off setting and widget removal',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      await mount(tester, edits: edits, active: true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(MapLightLayer), findsOneWidget);
      expect(
        (tester.widget<MapLightLayer>(find.byType(MapLightLayer)).clock
                as MapLightClock)
            .enabled,
        true,
      );
      await mount(tester, edits: edits, active: true, reduced: true);
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      await mount(tester, edits: edits, active: true, mode: 'off');
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'one agent selected with Shift; a click on a model only selects it',
    (tester) async {
      final edits = <Map<String, dynamic>>[], selection = <String>{};
      await mount(tester, edits: edits, selection: selection);
      await tester.tap(find.text('agent:a'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(find.text('agent:b'));
      await tester.pumpAndSettle();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(selection, {'agent:b'});
      await tester.tap(find.text('agent:a'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('model:r:n'));
      await tester.pump();
      expect(edits, isEmpty);
      expect(selection, {'model:r:n'});

      // Connecting stays a deliberate step.
      await tester.tap(find.byTooltip('Actions').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('model:r:n'));
      await tester.pump();
      expect(edits.single, {'source': 'agent:a', 'target': 'model:r:n'});
    },
  );
  testWidgets(
    'keyboard Connect uses the same reviewed edit and card movement saves layout',
    (tester) async {
      final edits = <Map<String, dynamic>>[], saved = <Map<String, dynamic>>[];
      await mount(tester, edits: edits, onLayout: saved.add);
      await tester.tap(find.byTooltip('Actions').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsOneWidget);
      await tester.tap(find.text('runtime:s'));
      await tester.pumpAndSettle();
      expect(edits.single, {'source': 'agent:a', 'target': 'runtime:s'});
      edits.clear();
      await tester.drag(find.text('Online agents'), const Offset(40, 60));
      await tester.pumpAndSettle();
      expect((saved.last['card_order'] as List), contains('1:agent:'));
      expect(saved.last.containsKey('cards'), false);
      expect(edits, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'group cards are dragged inside their column, with the places shown; '
    'no Move card menu; Ctrl+Up / Down by keyboard',
    (tester) async {
      final edits = <Map<String, dynamic>>[], saved = <Map<String, dynamic>>[];
      final base = fixtureGraph();
      final graph = {
        ...base,
        'nodes': [
          ...(base['nodes'] as List),
          {
            'id': 'skills:s',
            'kind': 'skills',
            'column': 0,
            'label': 'skills:s',
            'detail': '',
          },
        ],
      };
      await mount(
        tester,
        edits: edits,
        graph: graph,
        saved: {
          'cards': {
            '0:mcp:': [600, 400],
          },
        },
        onLayout: saved.add,
      );
      final mcpHeader = find
          .ancestor(
            of: find.text('MCP servers'),
            matching: find.byType(Positioned),
          )
          .first;
      final skillsHeader = find
          .ancestor(of: find.text('Skills'), matching: find.byType(Positioned))
          .first;
      expect(tester.getTopLeft(mcpHeader).dx, 17);
      expect(tester.getTopLeft(skillsHeader).dx, 17);
      expect(
        tester.getTopLeft(mcpHeader).dy,
        lessThan(tester.getTopLeft(skillsHeader).dy),
      );

      // No Move card menu any more: the header is dragged; its grip only
      // shows that.
      expect(
        find.descendant(
          of: mcpHeader,
          matching: find.byType(PopupMenuButton<String>),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: mcpHeader, matching: find.byTooltip('Move card')),
        findsOneWidget,
      );
      expect(find.text('Earlier card'), findsNothing);
      expect(find.text('Later card'), findsNothing);

      // Vertical drag shows the 2 px drop line inside the column and reorders on release,
      // while horizontal offset cannot move the card out of its column.
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('MCP servers')),
      );
      await gesture.moveBy(const Offset(250, 260));
      await tester.pump();
      final dropLine = find.byKey(const ValueKey('card-drop-line'));
      expect(dropLine, findsOneWidget);
      // A faint line in every gap of the column it can go to: above Skills
      // and below it.
      final gaps = [
        find.byKey(const ValueKey('card-gap-0')),
        find.byKey(const ValueKey('card-gap-1')),
      ];
      for (final gap in gaps) {
        expect(gap, findsOneWidget);
        expect(tester.getRect(gap).left, 17);
      }
      expect(
        tester.getRect(gaps[0]).top,
        lessThan(tester.getTopLeft(skillsHeader).dy),
      );
      expect(
        tester.getRect(gaps[1]).top,
        greaterThan(tester.getTopLeft(skillsHeader).dy),
      );
      final lineRect = tester.getRect(dropLine);
      expect(lineRect.left, 17);
      expect(lineRect.width, 266);
      expect(lineRect.height, 2);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(dropLine, findsNothing);
      expect(find.byKey(const ValueKey('card-gap-0')), findsNothing);
      expect(tester.getTopLeft(mcpHeader).dx, 17);
      expect(tester.getTopLeft(skillsHeader).dx, 17);
      expect(
        tester.getTopLeft(skillsHeader).dy,
        lessThan(tester.getTopLeft(mcpHeader).dy),
      );
      // By keyboard: the focus on the MCP card's header, Ctrl+Up puts it back
      // on top of its column.
      final element = mcpHeader.evaluate().single;
      for (var k = 0; k < 120; k++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final focused = FocusManager.instance.primaryFocus?.context;
        var inside = focused == element;
        focused?.visitAncestorElements((e) {
          if (e == element) inside = true;
          return !inside;
        });
        if (inside) break;
      }
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(mcpHeader).dy,
        lessThan(tester.getTopLeft(skillsHeader).dy),
      );
      expect(tester.getTopLeft(mcpHeader).dx, 17);
      expect(edits, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('while a box is moved, the box under it is neither selected nor '
      'highlighted; after the drop only the moved box is selected', (
    tester,
  ) async {
    final edits = <Map<String, dynamic>>[], saved = <Map<String, dynamic>>[];
    await mount(tester, edits: edits, onLayout: saved.add);
    // The frame of a box: 3 px while it is selected or a target, else 1 px.
    double frame(String id) {
      final face = tester
          .widgetList<Card>(
            find.descendant(
              of: find.byKey(ValueKey('map-node-$id')),
              matching: find.byType(Card),
            ),
          )
          .firstWhere((c) => c.key == null);
      return ((face.shape as RoundedRectangleBorder).side).width;
    }

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('agent:a')),
      kind: PointerDeviceKind.mouse,
    );
    final over = tester.getCenter(find.text('agent:b'));
    final start = tester.getCenter(find.text('agent:a'));
    for (var i = 1; i <= 20; i++) {
      await gesture.moveTo(Offset.lerp(start, over, i / 20)!);
      await tester.pump();
    }
    // Over agent:b: only the separators show; agent:b is no target, not lit.
    expect(find.byKey(const ValueKey('box-drop-line')), findsOneWidget);
    expect(frame('agent:b'), 1);
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect((saved.last['order'] as Map)['1:agent:'], ['agent:b', 'agent:a']);
    // The dropped box alone is selected.
    expect(frame('agent:a'), 3);
    expect(frame('agent:b'), 1);
    expect(edits, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a box dragged by its body moves inside its card, and '
      'connects when dragged out of it', (tester) async {
    final edits = <Map<String, dynamic>>[], saved = <Map<String, dynamic>>[];
    await mount(tester, edits: edits, onLayout: saved.add);
    // With the mouse on the box itself (not the grip), down inside its card.
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('agent:a')),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 20; i++) {
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('box-gap-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('box-drop-line')), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect((saved.last['order'] as Map)['1:agent:'], ['agent:b', 'agent:a']);
    expect(edits, isEmpty);
    expect(find.byKey(const ValueKey('box-drop-line')), findsNothing);
    // Out of its card onto a local LLM: the connection as before.
    final from = tester.getCenter(find.text('agent:b'));
    final to = tester.getCenter(find.text('runtime:s'));
    final drawing = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 1; i <= 20; i++) {
      await drawing.moveTo(Offset.lerp(from, to, i / 20)!);
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('box-drop-line')), findsNothing);
    await drawing.up();
    await tester.pumpAndSettle();
    expect(edits.single, {'source': 'agent:b', 'target': 'runtime:s'});
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'priority keeps manual positions and defers refresh under the mouse',
    (tester) async {
      final saved = <Map<String, dynamic>>[];
      const manual = {
        'order': {
          '1:agent:': ['agent:b', 'agent:a'],
        },
      };
      await mount(
        tester,
        edits: [],
        saved: manual,
        onLayout: saved.add,
        smartCards: true,
      );
      double top(String id) =>
          tester.getTopLeft(find.byKey(ValueKey('map-node-$id'))).dy;
      expect(top('agent:b'), lessThan(top('agent:a')));
      await tester.tap(find.byKey(const ValueKey('group-sort-1')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<bool>,
          'Installed & connected first',
        ),
      );
      await tester.pumpAndSettle();
      expect(saved.single['order'], manual['order']);
      expect(saved.single['priority_columns'], ['agents']);
      expect(top('agent:a'), lessThan(top('agent:b')));
      final pointer = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await pointer.addPointer(
        location: tester.getCenter(find.text('agent:a')),
      );
      await pointer.moveTo(tester.getCenter(find.text('agent:a')));
      await tester.pumpAndSettle();
      final refreshed = {
        ...fixtureGraph(),
        'edges': [
          {'source': 'agent:b', 'target': 'runtime:s', 'kind': 'uses'},
        ],
      };
      await mount(
        tester,
        edits: [],
        saved: manual,
        graph: refreshed,
        onLayout: saved.add,
        smartCards: true,
      );
      expect(top('agent:a'), lessThan(top('agent:b')));
      await pointer.moveTo(const Offset(2, 2));
      await pointer.removePointer();
      await tester.pumpAndSettle();
      expect(top('agent:b'), lessThan(top('agent:a')));
      await tester.drag(
        find.byKey(const ValueKey('reorder-agent:b')),
        const Offset(0, 220),
      );
      await tester.pumpAndSettle();
      expect(find.text('Switch to manual order to rearrange'), findsOneWidget);
      expect(saved, hasLength(1));
      await tester.tap(find.text('Manual order'));
      await tester.pumpAndSettle();
      expect(saved.last['priority_columns'], isEmpty);
      expect(saved.last['order'], manual['order']);
    },
  );

  testWidgets('a box dragged by its grip stays in its own card', (
    tester,
  ) async {
    // The rule of the map: an agent never goes into the providers' card (or
    // any other); its grip only finds places among the boxes of its card.
    final edits = <Map<String, dynamic>>[], saved = <Map<String, dynamic>>[];
    await mount(tester, edits: edits, onLayout: saved.add);
    final grip = find.byKey(const ValueKey('reorder-agent:a'));
    final runtime = tester.getCenter(find.text('runtime:s'));
    final gesture = await tester.startGesture(tester.getCenter(grip));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    // Far to the side and below everything: over the providers' column.
    await gesture.moveTo(Offset(runtime.dx, runtime.dy + 600));
    await tester.pump();
    final strong = find.byKey(const ValueKey('box-drop-line'));
    expect(strong, findsOneWidget);
    // The line stays in the agents' card: where its own gaps are, left of
    // the providers' column.
    expect(
      tester.getRect(strong).left,
      tester.getRect(find.byKey(const ValueKey('box-gap-0'))).left,
    );
    expect(tester.getRect(strong).right, lessThan(runtime.dx));
    await gesture.up();
    await tester.pumpAndSettle();
    final order = saved.last['order'] as Map;
    expect(order['1:agent:'], ['agent:b', 'agent:a']);
    // Nothing else changed its card, and no connection was made.
    expect(order.keys.where((k) => k != '1:agent:'), isEmpty);
    expect(edits, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reorder grip and provider hook preserve scene coordinates', (
    tester,
  ) async {
    final edits = <Map<String, dynamic>>[], saved = <Map<String, dynamic>>[];
    await mount(tester, edits: edits, onLayout: saved.add);
    // Dragged by its grip below the next box's middle: every place in its
    // card is shown, the one it goes to strongest; let go, it goes there.
    final grip = find.byKey(const ValueKey('reorder-agent:a'));
    final gesture = await tester.startGesture(tester.getCenter(grip));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 180));
    await tester.pump();
    expect(find.byKey(const ValueKey('box-gap-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('box-gap-1')), findsOneWidget);
    final strong = find.byKey(const ValueKey('box-drop-line'));
    expect(strong, findsOneWidget);
    expect(
      tester.getRect(strong).top,
      closeTo(tester.getRect(find.byKey(const ValueKey('box-gap-1'))).top, 1),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('box-drop-line')), findsNothing);
    expect(find.byKey(const ValueKey('box-gap-0')), findsNothing);
    expect((saved.last['order'] as Map)['1:agent:'], ['agent:b', 'agent:a']);
    // The moved box is selected already (no click needed): its hooks show.
    final hook = find
        .byTooltip(
          'Move this connection to another compatible box, or to empty space to disconnect.',
        )
        .first;
    final from = tester.getCenter(hook),
        to = tester.getCenter(find.text('runtime:s'));
    await tester.dragFrom(from, to - from);
    await tester.pumpAndSettle();
    expect(edits.single['target'], 'runtime:s');
    expect(edits.single['edge']['kind'], 'uses');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ctrl+Up / Ctrl+Down reorder a box inside its own card', (
    tester,
  ) async {
    // The keyboard's way now that the menu has no Move up / Move down.
    final edits = <Map<String, dynamic>>[], saved = <Map<String, dynamic>>[];
    await mount(tester, edits: edits, onLayout: saved.add);
    final box = find
        .ancestor(of: find.text('agent:a'), matching: find.byType(Card))
        .first;
    final element = box.evaluate().single;
    for (var i = 0; i < 80; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      var inside = focused == element;
      focused?.visitAncestorElements((e) {
        if (e == element) inside = true;
        return !inside;
      });
      if (inside) break;
    }
    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    expect(find.text('Move up'), findsNothing);
    await ctrl(LogicalKeyboardKey.arrowDown);
    expect((saved.last['order'] as Map)['1:agent:'], ['agent:b', 'agent:a']);
    final count = saved.length;
    await ctrl(LogicalKeyboardKey.arrowDown); // already last: nothing
    expect(saved, hasLength(count));
    await ctrl(LogicalKeyboardKey.arrowUp);
    expect((saved.last['order'] as Map)['1:agent:'], ['agent:a', 'agent:b']);
    expect(edits, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'connecting works by keyboard: Actions › Connect, Enter on the target',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      await mount(tester, edits: edits);
      Finder box(String label) => find
          .ancestor(of: find.text(label), matching: find.byType(Card))
          .first;
      // Tab until the focus is inside `target`.
      Future<void> tabTo(Finder target) async {
        final element = target.evaluate().single;
        for (var i = 0; i < 80; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          final focused = FocusManager.instance.primaryFocus?.context;
          if (focused == null) continue;
          var inside = focused == element;
          focused.visitAncestorElements((e) {
            if (e == element) inside = true;
            return !inside;
          });
          if (inside) return;
        }
        fail('not reachable by Tab');
      }

      await tabTo(
        find.descendant(
          of: box('agent:a'),
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter); // Connect
      await tester.pumpAndSettle();
      expect(find.text('Cancel'), findsOneWidget);
      await tabTo(box('runtime:r'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(edits.single, {'source': 'agent:a', 'target': 'runtime:r'});
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'smart card slot is hidden without helpers, changes no node or transform when opened, keeps one open, and fits Omarchy popup',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      await mount(tester, edits: edits, smartCards: false);
      expect(find.byType(MapSmartCard), findsNothing);

      final controller = TransformationController()
        ..value = (Matrix4.identity()..translateByDouble(10, 12, 0, 1));
      addTearDown(controller.dispose);
      final popup = Size(
        popupSize.width.toDouble(),
        popupSize.height.toDouble(),
      );
      await mount(
        tester,
        edits: edits,
        smartCards: true,
        controller: controller,
        size: popup,
      );
      await tester.pump(); // the map has fitted the window
      expect(find.byType(MapSmartCard), findsNWidgets(4));
      for (final (col, _) in mapSmartColumns) {
        final card = tester.widget<MapSmartCard>(
          find.byKey(ValueKey('smart-card-$col')),
        );
        expect(card.open, isFalse);
        expect(
          tester.getSize(find.byKey(ValueKey('smart-card-$col'))),
          const Size(266, 38),
        );
      }

      Map<String, Rect> nodeRects() => {
        for (final label in [
          'agent:a',
          'agent:b',
          'runtime:r',
          'runtime:s',
          'model:r:m',
          'model:r:n',
          'mcp:c',
        ])
          label: tester.getRect(find.text(label)),
      };
      final beforeNodes = nodeRects();
      final beforeMatrix = controller.value.clone();

      // Open the Agents smart card: node positions and transform do not change.
      await tester.tap(find.byKey(const ValueKey('smart-card-agents')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MapSmartCard>(
              find.byKey(const ValueKey('smart-card-agents')),
            )
            .open,
        isTrue,
      );
      expect(nodeRects(), beforeNodes);
      expect(controller.value, beforeMatrix);
      final agentsRect = tester.getRect(
        find.byKey(const ValueKey('smart-card-agents')),
      );
      expect(agentsRect.left, greaterThanOrEqualTo(0));
      expect(agentsRect.top, greaterThanOrEqualTo(0));
      expect(agentsRect.right, lessThanOrEqualTo(popup.width));
      expect(agentsRect.bottom, lessThanOrEqualTo(popup.height));

      // Zoom no longer moves column coordinates. At 80% all columns fit,
      // so opening the Smart Card should preserve the transform.
      controller.value = Matrix4.diagonal3Values(0.8, 0.8, 1);
      await tester.pump();
      final scaledNodes = nodeRects();
      final scaledMatrix = controller.value.clone();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('smart-card-models')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MapSmartCard>(
              find.byKey(const ValueKey('smart-card-agents')),
            )
            .open,
        isFalse,
      );
      expect(
        tester
            .widget<MapSmartCard>(
              find.byKey(const ValueKey('smart-card-models')),
            )
            .open,
        isTrue,
      );
      expect(
        find.byWidgetPredicate((w) => w is MapSmartCard && w.open),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Positioned>(
              find
                  .ancestor(
                    of: find.byKey(const ValueKey('smart-card-models')),
                    matching: find.byType(Positioned),
                  )
                  .first,
            )
            .left,
        922,
      );
      expect(nodeRects(), scaledNodes);
      expect(controller.value, scaledMatrix);
      final scaledModelsRect = tester.getRect(
        find.byKey(const ValueKey('smart-card-models')),
      );
      expect(scaledModelsRect.left, greaterThanOrEqualTo(0));
      expect(scaledModelsRect.right, lessThanOrEqualTo(popup.width));
      expect(scaledModelsRect.bottom, lessThanOrEqualTo(popup.height));

      // When cut off at scale 1.0 in 1100 × 760, opening Models keeps board left at 922
      // and brings it into view through the transform.
      await tester.tap(find.byKey(const ValueKey('smart-back')));
      await tester.pumpAndSettle();
      controller.value = Matrix4.identity();
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('smart-card-models')),
          matching: find.text('Ask AI…'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Positioned>(
              find
                  .ancestor(
                    of: find.byKey(const ValueKey('smart-card-models')),
                    matching: find.byType(Positioned),
                  )
                  .first,
            )
            .left,
        922,
      );
      final modelsRect = tester.getRect(
        find.byKey(const ValueKey('smart-card-models')),
      );
      expect(modelsRect.left, greaterThanOrEqualTo(0));
      expect(modelsRect.top, greaterThanOrEqualTo(0));
      expect(modelsRect.right, lessThanOrEqualTo(popup.width));
      expect(modelsRect.bottom, lessThanOrEqualTo(popup.height));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'open smart card sits above line handles so tapping over a handle does not reach it',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      await mount(tester, edits: edits, smartCards: true);
      await tester.tap(find.text('agent:a'));
      await tester.pumpAndSettle();
      final hook = find
          .byTooltip(
            'Move this connection to another compatible box, or to empty space to disconnect.',
          )
          .first;
      final hookCenter = tester.getCenter(hook);

      await tester.tap(find.byKey(const ValueKey('smart-card-providers')));
      await tester.pumpAndSettle();
      await tester.tapAt(hookCenter);
      await tester.pump();
      expect(find.text('Disconnect'), findsNothing);
      await tester.dragFrom(hookCenter, const Offset(0, 240));
      await tester.pump();
      expect(edits, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'opening smart card focuses the text field; Esc and Close return focus to the collapsed bar',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      await mount(tester, edits: edits, smartCards: true);
      final agentsCard = find.byKey(const ValueKey('smart-card-agents'));

      bool focusInside(Finder finder) {
        final focused = FocusManager.instance.primaryFocus?.context;
        if (focused == null) return false;
        final target = finder.evaluate().single;
        var inside = focused == target;
        focused.visitAncestorElements((e) {
          if (e == target) inside = true;
          return !inside;
        });
        return inside;
      }

      // Opening focuses the TextField inside the open smart card.
      await tester.tap(agentsCard);
      await tester.pumpAndSettle();
      expect(
        focusInside(
          find.descendant(of: agentsCard, matching: find.byType(TextField)),
        ),
        isTrue,
      );

      // Pressing Escape closes the card and returns focus to its collapsed bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<MapSmartCard>(agentsCard).open, isFalse);
      expect(
        focusInside(
          find.descendant(of: agentsCard, matching: find.byType(InkWell)).last,
        ),
        isTrue,
      );

      // Re-open with Enter on the focused collapsed bar, then click Close:
      // focus returns to the collapsed bar again.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(tester.widget<MapSmartCard>(agentsCard).open, isTrue);
      expect(
        focusInside(
          find.descendant(of: agentsCard, matching: find.byType(TextField)),
        ),
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('smart-back')));
      await tester.pumpAndSettle();
      expect(tester.widget<MapSmartCard>(agentsCard).open, isFalse);
      expect(
        focusInside(
          find.descendant(of: agentsCard, matching: find.byType(InkWell)).last,
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'the local helper names its server and always shows that it may pass the question on',
    (tester) async {
      final client = CoreClient(
        _FakeSmartTransport((method, params) async => <String, dynamic>{}),
      );
      await mount(
        tester,
        edits: <Map<String, dynamic>>[],
        smartCards: true,
        smartHelpers: const [
          {
            'command': 'local-helper',
            'name': 'Pi · Ollama at 127.0.0.1:11434 · qwen3:30b',
            'local': true,
          },
        ],
        client: client,
      );
      await tester.tap(find.byKey(const ValueKey('smart-card-agents')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Pi · Ollama at 127.0.0.1:11434 · qwen3:30b may pass your question on to other services (for example a cloud model); Maprisma cannot check this.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('no tokens'), findsNothing);
      expect(find.textContaining('on this PC'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'smart card states 1 to 6: 16 px status slot, helper cost before Ask, working cancel, clarify, redirect move, and error try again',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      final calls = <(String, Map<String, dynamic>)>[];
      var nextTaskState = 'running';
      Map<String, dynamic> nextResult = const {};
      final client = CoreClient(
        _FakeSmartTransport((method, params) async {
          // Each card reads its saved suggestions (ask_prompts) once: a
          // read, not a request; the checks below are about Ask and tasks.
          if (method == 'settings.get' || method == 'dictation.snapshot') {
            return <String, dynamic>{};
          }
          calls.add((method, Map<String, dynamic>.from(params)));
          switch (method) {
            case 'map.smart_ask':
              return {'task': 'task-1'};
            case 'tasks.status':
              return {
                'state': nextTaskState,
                if (nextTaskState == 'done') 'result': nextResult,
              };
            case 'tasks.cancel':
              return {'cancelled': true};
            default:
              throw StateError('Unexpected method $method');
          }
        }),
      );
      const helpers = [
        {'command': 'local-helper', 'name': 'Local helper', 'local': true},
        {'command': 'claude', 'name': 'Claude Code', 'local': false},
      ];
      await mount(
        tester,
        edits: edits,
        smartCards: true,
        smartHelpers: helpers,
        client: client,
      );

      // State 2: collapsed bar reserves a 16 px slot at its left and shows the default helper.
      final slots = find.byKey(const ValueKey('smart-status-slot'));
      expect(slots, findsNWidgets(4));
      expect(tester.getSize(slots.first), const Size(16, 16));
      expect(find.text(' · Local helper'), findsNWidgets(4));

      // Open Agents smart card (State 3: Idle).
      final agentsCard = find.byKey(const ValueKey('smart-card-agents'));
      await tester.tap(agentsCard);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('smart-forward-warning')),
        findsOneWidget,
      );
      expect(find.text('Set up or connect an agent…'), findsOneWidget);

      // Switching helper shows Uses plan/tokens before Ask; no request sent yet.
      await tester.tap(find.byKey(const ValueKey('smart-helper-select')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Claude Code').last);
      await tester.pumpAndSettle();
      expect(find.text('Uses plan/tokens'), findsOneWidget);
      expect(calls, isEmpty);
      // The choice holds for every card, with its check mark.
      expect(smartHelperChosen.value, 'claude');
      expect(
        find.byKey(const ValueKey('smart-helper-chosen')),
        findsNWidgets(4),
      );

      // Clicking Ask with blank prompt sends nothing.
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pump();
      expect(calls, isEmpty);

      // Typing text does not send; only clicking Ask sends map.smart_ask (State 4: Working).
      await tester.enterText(
        find.descendant(of: agentsCard, matching: find.byType(TextField)),
        'install qwencoder',
      );
      await tester.pump();
      expect(calls, isEmpty);
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pump();
      expect(calls.first.$1, 'map.smart_ask');
      expect(calls.first.$2, {
        'column': 'agents',
        'command': 'claude',
        'request': 'install qwencoder',
      });
      expect(find.text('Claude Code is checking Agents…'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      // Cancel in Working cancels the task and returns to Idle with the text kept.
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls.any((c) => c.$1 == 'tasks.cancel'), isTrue);
      expect(find.text('install qwencoder'), findsOneWidget);

      // State 6: Redirect on a column that is not Models, with Move to Models.
      calls.clear();
      nextTaskState = 'done';
      nextResult = {
        'helper': 'Claude Code',
        'local': false,
        'status': 'redirect',
        'instead': {
          'hint': 'Models are managed in the Models column.',
          'column': 'models',
          'request': 'install qwencoder',
        },
      };
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pumpAndSettle();
      expect(
        find.text('Models are managed in the Models column.'),
        findsOneWidget,
      );
      expect(find.text('Move to Models'), findsOneWidget);

      // Clicking Move to Models opens Models card and pre-fills prompt without auto-sending.
      calls.clear();
      await tester.tap(find.text('Move to Models'));
      await tester.pumpAndSettle();
      final modelsCard = find.byKey(const ValueKey('smart-card-models'));
      expect(tester.widget<MapSmartCard>(agentsCard).open, isFalse);
      expect(tester.widget<MapSmartCard>(modelsCard).open, isTrue);
      expect(calls, isEmpty);
      expect(
        tester
            .widget<TextField>(
              find.descendant(of: modelsCard, matching: find.byType(TextField)),
            )
            .controller
            ?.text,
        'install qwencoder',
      );

      // State 5: Clarify shows question and choice chips; clicking a chip sends answer.
      // Back to the local helper, for all cards.
      smartHelperChosen.value = null;
      await tester.pump();
      nextResult = {
        'helper': 'Local helper',
        'local': true,
        'status': 'clarify',
        'question': 'Which local LLM should run this model?',
        'choices': ['Ollama', 'llama.cpp'],
      };
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pumpAndSettle();
      expect(
        find.text('Which local LLM should run this model?'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: modelsCard,
          matching: find.byKey(const ValueKey('smart-forward-warning')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: modelsCard, matching: find.text('Local helper')),
        findsOneWidget,
      );
      expect(find.text('Ollama'), findsOneWidget);
      expect(find.text('llama.cpp'), findsOneWidget);

      // Clicking a choice chip sends map.smart_ask with answer; if it returns error,
      // Try again returns to prompt with text kept (no auto-retry).
      calls.clear();
      nextResult = {
        'helper': 'Local helper',
        'local': true,
        'status': 'error',
        'summary': 'Could not reach the search service.',
      };
      await tester.tap(find.text('Ollama'));
      await tester.pumpAndSettle();
      expect(calls.first.$1, 'map.smart_ask');
      expect(calls.first.$2, {
        'column': 'models',
        'command': 'local-helper',
        'request': 'install qwencoder',
        'answer': 'Ollama',
      });
      expect(find.text('Could not reach the search service.'), findsOneWidget);
      calls.clear();
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(
        tester
            .widget<TextField>(
              find.descendant(of: modelsCard, matching: find.byType(TextField)),
            )
            .controller
            ?.text,
        'install qwencoder',
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'smart card states 7 to 10: proposal words fit, omits Review on too_large, reviews and runs download, then connects via ConnectionReview',
    (tester) async {
      final edits = <Map<String, dynamic>>[];
      final calls = <(String, Map<String, dynamic>)>[];
      final applied = <Map<String, dynamic>>[];
      const gib = 1024 * 1024 * 1024;
      final client = CoreClient(
        _FakeSmartTransport((method, params) async {
          calls.add((method, Map<String, dynamic>.from(params)));
          switch (method) {
            case 'map.smart_ask':
              return {'task': 'ask-task'};
            case 'tasks.status':
              final task = params['task'] as String;
              if (task == 'ask-task') {
                return {
                  'state': 'done',
                  'result': {
                    'helper': 'Local helper',
                    'local': true,
                    'status': 'proposal',
                    'proposal': 'prop-1',
                    'summary': 'Found 3 models for Ollama.',
                    'limits': {
                      'gpu_name': 'AMD Radeon',
                      'vram': 12 * gib,
                      'ram': 32 * gib,
                      'free_disk': 80 * gib,
                    },
                    'candidates': [
                      {
                        'id': 'c1',
                        'title': 'Qwen2.5-Coder-7B-Q4_K_M.gguf',
                        'subtitle': 'bartowski/Qwen2.5-Coder-7B-GGUF · Ollama',
                        'reason': 'Fast coding model.',
                        'fit': 'ok',
                        'size': 5 * gib,
                        // From the core: the agents that can use a local LLM.
                        'connect': [
                          {'command': 'pi', 'name': 'Pi'},
                        ],
                      },
                      {
                        'id': 'c2',
                        'title': 'Qwen2.5-Coder-14B-Q4_K_M.gguf',
                        'subtitle': 'bartowski/Qwen2.5-Coder-14B-GGUF · Ollama',
                        'reason': 'Larger coding model.',
                        'fit': 'tight',
                        'size': 9 * gib,
                      },
                      {
                        'id': 'c3',
                        'title': 'Qwen2.5-Coder-72B-Q8_0.gguf',
                        'subtitle': 'bartowski/Qwen2.5-Coder-72B-GGUF · Ollama',
                        'reason': 'Exceeds memory.',
                        'fit': 'too_large',
                        'size': 75 * gib,
                      },
                    ],
                  },
                };
              }
              return {
                'state': 'done',
                'result': {'ok': true},
              };
            case 'map.smart_review':
              return {
                'title': 'Qwen2.5-Coder-7B-Q4_K_M.gguf',
                'subtitle': 'bartowski/Qwen2.5-Coder-7B-GGUF · Ollama',
                'size': 5 * gib,
                'fit': 'ok',
                'runtime': 'Ollama',
              };
            case 'map.smart_run':
              return {
                'task': 'run-task',
                'focus': ['runtime:ollama'],
              };
            case 'map.smart_connect':
              return {
                'plan': 'plan-1',
                'empty': false,
                'command': 'pi',
                'item': 'ollama',
                'remove': false,
                'files': [
                  {'path': '~/.pi/agent/models.json', 'added': 2, 'removed': 0},
                ],
                'links_add': [],
                'links_remove': [],
              };
            case 'connections.apply':
              return {'ok': true, 'undo': 'undo-1'};
            default:
              throw StateError('Unexpected method $method');
          }
        }),
      );
      const helpers = [
        {'command': 'local-helper', 'name': 'Local helper', 'local': true},
        {'command': 'claude', 'name': 'Claude Code', 'local': false},
      ];
      await mount(
        tester,
        edits: edits,
        smartCards: true,
        smartHelpers: helpers,
        client: client,
        onSmartApplied: applied.add,
      );

      final modelsCard = find.byKey(const ValueKey('smart-card-models'));
      await tester.tap(modelsCard);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: modelsCard, matching: find.byType(TextField)),
        'coding model for ollama',
      );
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pumpAndSettle();

      // State 7: Proposal shows PC limits, worded fit, and Review only on ok/tight.
      expect(find.text('Found 3 models for Ollama.'), findsOneWidget);
      expect(
        find.text('PC: 12.0 GiB VRAM · 32.0 GiB RAM · 80.0 GiB free'),
        findsOneWidget,
      );
      expect(find.text('Fits in VRAM'), findsOneWidget);
      expect(find.text('Uses RAM offload'), findsOneWidget);
      expect(find.text('Too large for this PC'), findsOneWidget);
      expect(find.byKey(const ValueKey('smart-review-c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('smart-review-c2')), findsOneWidget);
      expect(find.byKey(const ValueKey('smart-review-c3')), findsNothing);

      // State 8: Clicking Review calls map.smart_review and shows SmartModelDownloadReview (TaskReview).
      await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
      await tester.pumpAndSettle();
      expect(calls.last.$1, 'map.smart_review');
      expect(calls.last.$2, {'proposal': 'prop-1', 'candidate': 'c1'});
      expect(find.byType(SmartModelDownloadReview), findsOneWidget);
      expect(find.byType(TaskReview), findsOneWidget);
      expect(
        find.text('Download Qwen2.5-Coder-7B-Q4_K_M.gguf?'),
        findsOneWidget,
      );

      // Cancelling review keeps the proposal in State 7.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(SmartModelDownloadReview), findsNothing);
      expect(find.byKey(const ValueKey('smart-review-c1')), findsOneWidget);

      // Re-open review and confirm: runs map.smart_run (State 9) and arrives at State 10 (Done).
      await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(calls.any((c) => c.$1 == 'map.smart_run'), isTrue);
      expect(
        find.text('Qwen2.5-Coder-7B-Q4_K_M.gguf is ready.'),
        findsOneWidget,
      );
      expect(
        find.text('Connect it to an agent now? (Optional)'),
        findsOneWidget,
      );
      // The agents the core names (those the manual Connect offers), not
      // the helpers: Claude Code has no local LLM connector.
      expect(find.widgetWithText(ActionChip, 'Pi'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Claude Code'), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Local helper'), findsNothing);

      // Clicking Pi calls map.smart_connect and shows ConnectionReview.
      await tester.tap(find.widgetWithText(ActionChip, 'Pi'));
      await tester.pumpAndSettle();
      expect(calls.last.$1, 'map.smart_connect');
      expect(calls.last.$2, {
        'proposal': 'prop-1',
        'candidate': 'c1',
        'agent': 'pi',
      });
      expect(find.byType(ConnectionReview), findsOneWidget);

      // Clicking Apply in ConnectionReview calls connections.apply, records Undo, and closes the card.
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(calls.last.$1, 'connections.apply');
      expect(calls.last.$2, {'plan': 'plan-1'});
      expect(applied.last['undo'], 'undo-1');
      expect(tester.widget<MapSmartCard>(modelsCard).open, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'smart card texts exist in all 8 languages and steps are operable by keyboard',
    (tester) async {
      const smartKeys = [
        'Ask AI…',
        'Ask AI',
        'Ask AI · {0}',
        'Ask for this column…',
        'Back',
        '{0} may pass your question on to other services (for example a cloud model); Maprisma cannot check this.',
        'Uses plan/tokens',
        'Ask',
        'Find an MCP server or skill…',
        'Set up or connect an agent…',
        'Set up or tune a provider…',
        'Find or connect a model…',
        '{0} is checking {1}…',
        'Ask again',
        'Move to {0}',
        'Try again',
        'PC: {0} VRAM · {1} RAM · {2} free',
        'PC: {0} RAM · {1} free',
        'Fits in VRAM',
        'Uses RAM offload',
        'Too large for this PC',
        'Review',
        'Download {0}?',
        'Runtime',
        '{0} is ready.',
        'Connect it to an agent now? (Optional)',
        'Done',
      ];
      for (final lang in ['de', 'es', 'fr', 'it', 'nl', 'pl', 'pt']) {
        final file = File('../translations/$lang.json');
        final table = jsonDecode(file.readAsStringSync()) as Map;
        for (final key in smartKeys) {
          expect(
            table[key],
            isA<String>(),
            reason: 'Missing $lang translation for $key',
          );
          expect((table[key] as String).isNotEmpty, isTrue);
        }
      }

      // Keyboard navigation through the smart card with German translations.
      final deTable =
          jsonDecode(File('../translations/de.json').readAsStringSync()) as Map;
      final calls = <String>[];
      final client = CoreClient(
        _FakeSmartTransport((method, params) async {
          calls.add(method);
          if (method == 'map.smart_ask') return {'task': 't1'};
          if (method == 'tasks.status') {
            return {
              'state': 'done',
              'result': {
                'helper': 'Local helper',
                'local': true,
                'status': 'redirect',
                'instead': {'hint': 'Nur Modelle.'},
              },
            };
          }
          throw StateError('Unexpected $method');
        }),
      );
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var isOpen = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => MapSmartCard(
                column: 'models',
                title: 'Models',
                open: isOpen,
                onToggle: () => update(() => isOpen = !isOpen),
                tr: (k) => deTable[k] is String ? deTable[k] as String : k,
                helpers: const [
                  {
                    'command': 'local-helper',
                    'name': 'Lokaler Helfer',
                    'local': true,
                  },
                ],
                client: client,
              ),
            ),
          ),
        ),
      );
      expect(find.text('KI fragen…'), findsOneWidget);
      await tester.tap(find.text('KI fragen…'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Lokaler Helfer kann deine Frage an andere Dienste weitergeben (zum Beispiel an ein Cloud-Modell); Maprisma kann das nicht prüfen.',
        ),
        findsOneWidget,
      );
      expect(find.text('Lokal, keine Tokens'), findsNothing);
      expect(find.text('Modell finden oder verbinden…'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'qwen');
      // Enter in the field asks (as the Launcher); Ctrl+Enter is a new line.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        'qwen\n',
      );
      expect(calls, isNot(contains('map.smart_ask')));
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      expect(calls, contains('map.smart_ask'));
      expect(find.text('Nur Modelle.'), findsOneWidget);
      expect(find.text('Erneut fragen'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'collapsing or pressing Esc during a run keeps the download going; collapsing during working returns to a usable prompt',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final calls = <String>[];
      var askDone = false;
      var runDone = false;
      final client = CoreClient(
        _FakeSmartTransport((method, params) async {
          calls.add(method);
          switch (method) {
            case 'map.smart_ask':
              return {'task': 'ask-1'};
            case 'map.smart_review':
              return {
                'title': 'Qwen 2.5 Coder 7B',
                'subtitle': 'Q4_K_M',
                'size': 4683073920,
                'fit': 'ok',
                'runtime': 'Ollama',
              };
            case 'map.smart_run':
              return {'task': 'run-1'};
            case 'tasks.cancel':
              return {'state': 'stopped'};
            case 'tasks.status':
              if (params['task'] == 'ask-1') {
                if (!askDone) {
                  return {'state': 'running'};
                }
                return {
                  'state': 'done',
                  'result': {
                    'helper': 'Local helper',
                    'local': true,
                    'status': 'proposal',
                    'proposal': 'prop-1',
                    'summary': 'Found 1 model.',
                    'limits': {
                      'vram': 8589934592,
                      'ram': 17179869184,
                      'free_disk': 53687091200,
                    },
                    'candidates': [
                      {
                        'id': 'c1',
                        'title': 'Qwen 2.5 Coder 7B',
                        'subtitle': 'Q4_K_M',
                        'reason': 'Fast.',
                        'fit': 'ok',
                        'size': 4683073920,
                      },
                    ],
                  },
                };
              }
              if (params['task'] == 'run-1') {
                if (!runDone) {
                  return {
                    'state': 'running',
                    'fraction': 0.5,
                    'text': 'Downloading 50%…',
                  };
                }
                return {
                  'state': 'done',
                  'result': {'ok': true},
                };
              }
              throw StateError('Unknown task ${params['task']}');
            default:
              throw StateError('Unexpected $method');
          }
        }),
      );

      var isOpen = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => MapSmartCard(
                column: 'models',
                title: 'Models',
                open: isOpen,
                onToggle: () => update(() => isOpen = !isOpen),
                tr: (k) => k,
                helpers: const [
                  {
                    'command': 'local-helper',
                    'name': 'Local helper',
                    'local': true,
                  },
                ],
                client: client,
              ),
            ),
          ),
        ),
      );

      // 1. Back during working cancels the ask and returns to the main Ask AI
      // page with the text kept; Back there goes to the map.
      await tester.tap(find.text('Ask AI…'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'qwen coder');
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pump();
      expect(find.text('Local helper is checking Models…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('smart-back')));
      await tester.pumpAndSettle();
      expect(isOpen, isTrue);
      expect(calls, contains('tasks.cancel'));
      expect(find.widgetWithText(TextField, 'qwen coder'), findsOneWidget);
      expect(find.byKey(const ValueKey('smart-send')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('smart-back')));
      await tester.pumpAndSettle();
      expect(isOpen, isFalse);

      // Reopen: prompt is back in idle state with 'qwen coder' preserved and Ask usable.
      calls.clear();
      await tester.tap(find.text('Ask AI…'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'qwen coder'), findsOneWidget);
      expect(find.byKey(const ValueKey('smart-send')), findsOneWidget);

      // 2. Start ask -> proposal -> review -> running download.
      askDone = true;
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pumpAndSettle();
      expect(find.text('Found 1 model.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Downloading 50%…'), findsOneWidget);

      // Collapse via button while download is running -> no tasks.cancel sent.
      calls.clear();
      await tester.tap(find.byKey(const ValueKey('smart-back')));
      await tester.pump();
      expect(isOpen, isFalse);
      expect(calls, isNot(contains('tasks.cancel')));

      // Reopen while still running -> still shows progress, then press Esc -> no tasks.cancel sent.
      await tester.tap(find.text('Ask AI…'));
      await tester.pump();
      expect(isOpen, isTrue);
      expect(find.text('Downloading 50%…'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(isOpen, isFalse);
      expect(calls, isNot(contains('tasks.cancel')));

      // Finish download in background while collapsed, then reopen -> shows done.
      runDone = true;
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('Ask AI…'));
      await tester.pumpAndSettle();
      expect(find.text('Qwen 2.5 Coder 7B is ready.'), findsOneWidget);
      expect(calls, isNot(contains('tasks.cancel')));
    },
  );

  testWidgets(
    'tasks.status state "stopped" returns working to prompt and running download to proposal',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var askState = 'stopped';
      var runState = 'stopped';
      final client = CoreClient(
        _FakeSmartTransport((method, params) async {
          switch (method) {
            case 'map.smart_ask':
              return {'task': 'ask-1'};
            case 'map.smart_review':
              return {
                'title': 'Qwen 2.5 Coder 7B',
                'subtitle': 'Q4_K_M',
                'size': 4683073920,
                'fit': 'ok',
                'runtime': 'Ollama',
              };
            case 'map.smart_run':
              return {'task': 'run-1'};
            case 'tasks.status':
              if (params['task'] == 'ask-1') {
                if (askState != 'done') return {'state': askState};
                return {
                  'state': 'done',
                  'result': {
                    'helper': 'Local helper',
                    'local': true,
                    'status': 'proposal',
                    'proposal': 'prop-1',
                    'summary': 'Found 1 model.',
                    'candidates': [
                      {
                        'id': 'c1',
                        'title': 'Qwen 2.5 Coder 7B',
                        'subtitle': 'Q4_K_M',
                        'reason': 'Fast.',
                        'fit': 'ok',
                        'size': 4683073920,
                      },
                    ],
                  },
                };
              }
              return {'state': runState};
            default:
              throw StateError('Unexpected $method');
          }
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapSmartCard(
              column: 'models',
              title: 'Models',
              open: true,
              onToggle: () {},
              tr: (k) => k,
              helpers: const [
                {
                  'command': 'local-helper',
                  'name': 'Local helper',
                  'local': true,
                },
              ],
              client: client,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Working task answering "stopped" returns to idle prompt with text kept.
      await tester.enterText(find.byType(TextField), 'qwen');
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'qwen'), findsOneWidget);
      expect(find.byKey(const ValueKey('smart-send')), findsOneWidget);

      // 2. Running download answering "stopped" returns to proposal, not error.
      askState = 'done';
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pumpAndSettle();
      expect(find.text('Found 1 model.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(find.text('Found 1 model.'), findsOneWidget);
      expect(find.byKey(const ValueKey('smart-review-c1')), findsOneWidget);
    },
  );

  testWidgets(
    'after a failed download, "Try again" returns to the proposal (not the prompt) so the candidate can be started again without spending tokens',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var askCalls = 0;
      var runCalls = 0;
      var runState = 'failed';
      final client = CoreClient(
        _FakeSmartTransport((method, params) async {
          switch (method) {
            case 'map.smart_ask':
              askCalls++;
              return {'task': 'ask-1'};
            case 'map.smart_review':
              return {
                'title': 'Qwen 2.5 Coder 7B',
                'subtitle': 'Q4_K_M',
                'size': 4683073920,
                'fit': 'ok',
                'runtime': 'Ollama',
              };
            case 'map.smart_run':
              runCalls++;
              return {'task': 'run-$runCalls'};
            case 'tasks.status':
              if (params['task'] == 'ask-1') {
                return {
                  'state': 'done',
                  'result': {
                    'helper': 'Local helper',
                    'local': true,
                    'status': 'proposal',
                    'proposal': 'prop-1',
                    'summary': 'Found 1 model.',
                    'candidates': [
                      {
                        'id': 'c1',
                        'title': 'Qwen 2.5 Coder 7B',
                        'subtitle': 'Q4_K_M',
                        'reason': 'Fast.',
                        'fit': 'ok',
                        'size': 4683073920,
                      },
                    ],
                  },
                };
              }
              if (runState == 'done') {
                return {
                  'state': 'done',
                  'result': {'ok': true},
                };
              }
              return {'state': runState};
            default:
              throw StateError('Unexpected $method');
          }
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapSmartCard(
              column: 'models',
              title: 'Models',
              open: true,
              onToggle: () {},
              tr: (k) => k,
              helpers: const [
                {
                  'command': 'local-helper',
                  'name': 'Local helper',
                  'local': true,
                },
              ],
              client: client,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'qwen');
      await tester.tap(find.byKey(const ValueKey('smart-send')));
      await tester.pumpAndSettle();
      expect(askCalls, 1);
      expect(find.text('Found 1 model.'), findsOneWidget);

      // Start download -> fails -> shows error.
      await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(runCalls, 1);
      expect(find.text('The action could not be completed.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      // Clicking "Try again" returns to the proposal (not the prompt) and starts again on Review -> Download.
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Found 1 model.'), findsOneWidget);
      expect(find.byKey(const ValueKey('smart-review-c1')), findsOneWidget);
      expect(askCalls, 1);

      runState = 'done';
      await tester.tap(find.byKey(const ValueKey('smart-review-c1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(runCalls, 2);
      expect(askCalls, 1);
      expect(find.text('Qwen 2.5 Coder 7B is ready.'), findsOneWidget);
    },
  );

  group('the map fits the window', () {
    double scaleOf(TransformationController c) => c.value.entry(0, 0);

    testWidgets('narrow window zooms out, wider window follows', (
      tester,
    ) async {
      final controller = TransformationController();
      addTearDown(controller.dispose);
      const narrow = Size(500, 800);
      await mount(tester, edits: [], controller: controller, size: narrow);
      await tester.pump();
      final small = scaleOf(controller);
      expect(small, lessThan(1));

      tester.view.physicalSize = const Size(700, 800);
      await mount(
        tester,
        edits: [],
        controller: controller,
        size: const Size(700, 800),
      );
      await tester.pump();
      expect(scaleOf(controller), greaterThan(small));
    });

    testWidgets('center remains stable after panning, zoom and resize', (
      tester,
    ) async {
      final controller = TransformationController();
      addTearDown(controller.dispose);
      await mount(
        tester,
        edits: [],
        controller: controller,
        size: const Size(1000, 400),
      );
      final viewer = find.byType(InteractiveViewer);
      expect(tester.getTopLeft(viewer).dy, 56);
      final center = tester.getSize(viewer).center(Offset.zero);
      zoomMap(controller, 1.65);
      scrollMap(controller, const Offset(19, 40));
      final before = controller.toScene(center);
      for (var i = 0; i < 10; i++) {
        zoomMap(controller, 1.25);
        expect((controller.toScene(center) - before).distance, lessThan(1));
        zoomMap(controller, .8);
      }
      await tester.pump();
      expect((controller.toScene(center) - before).distance, lessThan(1));
      await mount(
        tester,
        edits: [],
        controller: controller,
        size: const Size(900, 380),
      );
      expect(
        (controller.toScene(tester.getSize(viewer).center(Offset.zero)) -
                before)
            .distance,
        lessThan(1),
      );
      zoomMap(controller, 0);
      await tester.pump();
      final frame = mapFrame[controller]!;
      expect(
        controller.toScene(frame.viewport.center(Offset.zero)).dx,
        closeTo(frame.bounds.center.dx, 1),
      );
      expect(
        controller.toScene(frame.viewport.center(Offset.zero)).dy,
        closeTo(frame.bounds.center.dy, 1),
      );
    });

    testWidgets('summary changes at zoom thresholds without moving boxes', (
      tester,
    ) async {
      final controller = TransformationController();
      addTearDown(controller.dispose);
      await mount(
        tester,
        edits: [],
        controller: controller,
        smartCards: true,
        saved: {
          'column_widths': {'agents': 310},
        },
      );
      String summary() => tester
          .widget<Text>(find.byKey(const ValueKey('map-summary-agent:a')))
          .data!;
      final box = find.byKey(const ValueKey('map-node-agent:a'));
      Rect rect() {
        final w = tester.widget<Positioned>(box);
        return Rect.fromLTWH(w.left!, w.top!, w.width!, w.height!);
      }

      final initial = rect();
      final original = summary();
      zoomMap(controller, 1.35);
      await tester.pump();
      expect(summary(), contains('runtime:r'));
      expect(rect(), initial);
      zoomMap(controller, .45);
      await tester.pump();
      expect(summary(), original);
      final frame = mapFrame[controller]!;
      expect(
        (controller.toScene(frame.viewport.center(Offset.zero)) -
                frame.bounds.center)
            .distance,
        lessThan(1),
      );
      expect(rect(), initial);
    });

    testWidgets('manual zoom follows both viewport dimensions until Ctrl+0', (
      tester,
    ) async {
      final controller = TransformationController();
      addTearDown(controller.dispose);
      Future<void> resize(double width, [double height = 600]) async {
        await mount(
          tester,
          edits: [],
          controller: controller,
          size: Size(width, height),
        );
        await tester.pump();
      }

      await resize(800);
      final fit = scaleOf(controller);
      await tester.tap(find.byKey(const ValueKey('map-zoom-in')));
      await tester.pump();
      final chosen = scaleOf(controller);
      expect(chosen, closeTo(fit * 1.25, .0001));
      final height = mapFrame[controller]!.viewport.height;
      await resize(640, 480);
      final ratio = mapFrame[controller]!.viewport.height / height;
      expect(scaleOf(controller), closeTo(chosen * ratio, .0001));
      await resize(640, 700);
      expect(scaleOf(controller), closeTo(chosen * .8, .0001));
      await resize(240);
      expect(scaleOf(controller), closeTo(chosen * .3, .0001));
      await resize(2400, 1800);
      expect(scaleOf(controller), 2);
      await resize(800);
      expect(scaleOf(controller), closeTo(chosen, .0001));

      zoomMap(controller, 1.25);
      await resize(640);
      expect(scaleOf(controller), closeTo(chosen, .0001));
      zoomMap(controller, 0);
      await resize(800);
      expect(scaleOf(controller), closeTo(fit, .0001));
    });

    testWidgets('a supplied benchmark scale stays fixed until Ctrl+0', (
      tester,
    ) async {
      final controller = TransformationController();
      addTearDown(controller.dispose);
      await mount(
        tester,
        edits: [],
        controller: controller,
        size: const Size(500, 800),
      );
      await tester.pump();
      controller.value = Matrix4.diagonal3Values(1.5, 1.5, 1);
      await mount(
        tester,
        edits: [],
        controller: controller,
        size: const Size(700, 800),
      );
      await tester.pump();
      expect(scaleOf(controller), 1.5);

      zoomMap(controller, 0);
      await tester.pump();
      expect(scaleOf(controller), lessThan(1));
    });
  });

  group('map columns and zoom', () {
    Future<List<List<String>>> columns(
      WidgetTester tester, {
      required Size size,
      List<String> layers = const [
        'agents',
        'online',
        'local',
        'models',
        'mcp',
        'skills',
      ],
    }) async {
      final changed = <List<String>>[];
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapEditor(
              graph: fixtureGraph(),
              saved: const {},
              onEdit: (_) async {},
              tr: (s) => s,
              layers: layers,
              onLayers: changed.add,
            ),
          ),
        ),
      );
      await tester.pump();
      return changed;
    }

    FilterChip chip(WidgetTester tester, int col) =>
        tester.widget<FilterChip>(find.byKey(ValueKey('map-column-$col')));

    testWidgets('additional usage: on, off and not known', (tester) async {
      Future<void> show(Map<String, dynamic>? extra) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AgentUsage(
                tr: (s) => s,
                info: {
                  'model': '',
                  'plan': 'Max 5x',
                  'providers': const [],
                  'limits': const [],
                  'extra_usage': extra,
                },
              ),
            ),
          ),
        ),
      );
      await show({'on': true, 'url': 'https://example.test/usage'});
      expect(find.byIcon(Icons.warning_amber), findsOneWidget);
      expect(find.textContaining('it can cost extra'), findsOneWidget);
      expect(find.textContaining('https://example.test/usage'), findsOneWidget);
      await show({'on': false, 'url': ''});
      expect(find.textContaining('it stops at'), findsOneWidget);
      await show(null);
      expect(find.textContaining('Not known on this PC'), findsOneWidget);
    });

    testWidgets('every symbol fits the narrowest card on Linux', (
      tester,
    ) async {
      Widget symbol(IconData icon) => IconButton(
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 26, minHeight: 24),
        onPressed: () {},
        icon: Icon(icon, size: 16),
      );
      tester.view.physicalSize = const Size(640, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapEditor(
              graph: {
                ...fixtureGraph(),
                'activity': {
                  'a': {
                    'subagents_supported': true,
                    'active_subagents': 2,
                    'children': [{}, {}, {}],
                  },
                },
                'traffic': {
                  'a': {'connections': 7, 'rate_in': 1, 'rate_out': 1},
                },
              },
              saved: const {},
              onEdit: (_) async {},
              tr: (s) => s,
              onSubagents: (_) {},
              controls: (_) => Row(
                children: [
                  for (final icon in [
                    Icons.info_outline,
                    Icons.bar_chart_outlined,
                    Icons.play_arrow,
                    Icons.terminal,
                    Icons.stop,
                  ])
                    symbol(icon),
                ],
              ),
              layers: const ['agents', 'online', 'local'],
              onLayers: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('many connections get a page instead of a long menu', (
      tester,
    ) async {
      final graph = fixtureGraph();
      final nodes = graph['nodes'] as List;
      final edges = graph['edges'] as List;
      for (var i = 0; i < 5; i++) {
        nodes.add({
          'id': 'mcp:$i',
          'kind': 'mcp',
          'column': 0,
          'label': 'server $i',
          'detail': '',
        });
        edges.add({'source': 'agent:a', 'target': 'mcp:$i', 'kind': 'mcp'});
      }
      await mount(tester, edits: [], graph: graph);
      await tester.tap(
        find.descendant(
          of: find
              .ancestor(of: find.text('agent:a'), matching: find.byType(Card))
              .first,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Move connection:'), findsNothing);
      await tester.tap(find.text('Move connection…'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(SimpleDialogOption, 'server 4'),
        findsOneWidget,
      );
    });

    testWidgets('a narrow window fits every selected column', (tester) async {
      await columns(tester, size: const Size(1036, 900));
      expect(find.text('agent:a'), findsWidgets);
      expect(find.text('runtime:r'), findsWidgets);
      expect(find.text('mcp:c'), findsWidgets);
      expect(find.text('model:r:m'), findsWidgets);
      for (var i = 0; i < 4; i++) {
        expect(chip(tester, i).selected, isTrue);
      }
    });

    testWidgets('a wide window shows every column the filter keeps', (
      tester,
    ) async {
      await columns(tester, size: const Size(1600, 900));
      expect(find.text('mcp:c'), findsWidgets);
      expect(find.text('model:r:m'), findsWidgets);
      await columns(
        tester,
        size: const Size(1600, 900),
        layers: const ['agents', 'online', 'local', 'mcp', 'skills'],
      );
      await tester.pump();
      expect(find.text('model:r:m'), findsNothing);
      expect(find.text('mcp:c'), findsWidgets);
    });

    testWidgets('the filter turns a whole column off', (tester) async {
      final changed = await columns(tester, size: const Size(1600, 900));
      await tester.tap(find.byKey(const ValueKey('map-column-2')));
      // Models need a provider, so they go with it.
      expect(changed.single.toSet(), {'agents', 'mcp', 'skills'});
    });

    testWidgets('a narrow window keeps only the two selected outer columns', (
      tester,
    ) async {
      await columns(
        tester,
        size: const Size(1036, 900),
        layers: const ['models', 'mcp', 'skills'],
      );
      expect(find.text('mcp:c'), findsWidgets);
      expect(find.text('model:r:m'), findsWidgets);
      expect(find.text('agent:a'), findsNothing);
      expect(find.text('runtime:r'), findsNothing);
    });

    testWidgets('a column that needs another brings it along', (tester) async {
      final changed = await columns(
        tester,
        size: const Size(1600, 900),
        layers: const ['online', 'local', 'models'],
      );
      await tester.tap(find.byKey(const ValueKey('map-column-0')));
      expect(changed.single.toSet(), containsAll(['mcp', 'skills', 'agents']));
    });

    testWidgets('resizing never hides selected columns or writes filters', (
      tester,
    ) async {
      final changes = await columns(tester, size: const Size(1700, 900));
      for (final size in [
        const Size(1300, 700),
        const Size(500, 400),
        const Size(1800, 950),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        final view = tester.getRect(find.byType(InteractiveViewer));
        for (final id in ['agent:a', 'runtime:r', 'model:r:m', 'mcp:c']) {
          final rect = tester.getRect(find.byKey(ValueKey('map-node-$id')));
          expect(view.contains(rect.topLeft), isTrue);
          expect(view.contains(rect.bottomRight), isTrue);
        }
        for (var i = 0; i < 4; i++) {
          expect(chip(tester, i).selected, isTrue);
        }
      }
      expect(changes, isEmpty);
    });

    testWidgets('a connection move is cancelled when its column is hidden', (
      tester,
    ) async {
      final edits = <Map<String, dynamic>>[];
      var layers = const [
        'agents',
        'online',
        'local',
        'models',
        'mcp',
        'skills',
      ];
      late StateSetter rebuild;
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MapEditor(
                  graph: fixtureGraph(),
                  saved: const {},
                  onEdit: (e) async => edits.add(e),
                  tr: (s) => s,
                  layers: layers,
                  onLayers: (next) => setState(() => layers = next),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump();
      // The model in use hangs off its provider: runtime:r → model:r:m.
      await tester.tap(find.text('model:r:m'));
      await tester.pumpAndSettle();
      final hooks = find.byTooltip(
        'Move this connection to another compatible box, or to empty space to disconnect.',
      );
      await tester.tap(hooks.last);
      await tester.pump();
      expect(find.text('Disconnect'), findsOneWidget);

      // Hide the Models column while the connection move is active:
      // the move is cancelled and tapping another node does not emit an edit.
      rebuild(
        () => layers = const ['agents', 'online', 'local', 'mcp', 'skills'],
      );
      await tester.pump();
      expect(find.text('Disconnect'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
      await tester.tap(find.text('runtime:s'));
      await tester.pump();
      expect(edits, isEmpty);
    });

    testWidgets(
      'agent cards show badges, compact symbols, traffic dialog, Details, and red Stop only while running',
      (tester) async {
        final base = fixtureGraph();
        final nodes = [
          for (final n in (base['nodes'] as List).cast<Map<String, dynamic>>())
            if (n['id'] == 'agent:a')
              {...n, 'status': 'running', 'running_in_app': true}
            else if (n['id'] == 'agent:b')
              {...n, 'status': 'idle', 'running_in_app': false}
            else
              n,
        ];
        final graph = <String, dynamic>{
          ...base,
          'nodes': nodes,
          'agent_badges': {
            'agent:a': {
              'kind': 'cost',
              'label': '80%',
              'colour': 'yellow',
              'tip': 'Limit',
            },
          },
          'usage_boxes': {
            'agent:a': {
              'model': 'claude',
              'parts': [
                [r'$1.20', 'green'],
              ],
            },
          },
          'activity': {
            'a': {
              'working': true,
              'active_subagents': 1,
              'subagents_supported': true,
              'children': [
                {'id': 'sub1'},
                {'id': 'sub2'},
              ],
            },
          },
          'traffic': {
            'a': {
              'connections': 3,
              'rate_in': 2048,
              'rate_out': 512,
              'received': 10240,
              'sent': 4096,
              'places': [
                {
                  'name': 'Anthropic API',
                  'kind': 'api',
                  'received': 8192,
                  'sent': 2048,
                  'connections': 2,
                },
              ],
              'programs': [
                {'name': 'claude', 'received': 8192, 'sent': 2048},
              ],
            },
          },
        };
        final subagents = <String>[], opened = <Map<String, dynamic>>[];
        tester.view.physicalSize = const Size(1100, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MapEditor(
                graph: graph,
                saved: const {},
                onEdit: (_) async {},
                tr: (s) => s,
                onSubagents: subagents.add,
                onOpen: opened.add,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);

        // Title shows limit badge and usage box.
        expect(find.byType(AgentBadge), findsOneWidget);
        expect(find.text('80%'), findsOneWidget);
        expect(find.byType(UsageBoxLabel), findsOneWidget);
        expect(find.text(r'$1.20'), findsOneWidget);

        // The usage text floats after the name; the badge sits right before
        // the menu, and the menu stays where it is on cards without them.
        final badge = tester.getRect(find.byType(AgentBadge));
        final usage = tester.getRect(find.byType(UsageBoxLabel));
        final menus = [
          for (final e in find.byType(PopupMenuButton<String>).evaluate())
            tester.getRect(find.byWidget(e.widget)),
        ];
        final own =
            (menus
                    .where(
                      (m) =>
                          (m.center.dy - badge.center.dy).abs() < 20 &&
                          m.left >= badge.left,
                    )
                    .toList()
                  ..sort((a, b) => a.left.compareTo(b.left)))
                .first;
        expect(usage.right, lessThanOrEqualTo(badge.left));
        // ... centred between the end of the name and the battery.
        final title = find.ancestor(
          of: find.byType(UsageBoxLabel),
          matching: find.byType(CardTitle),
        );
        final name = tester.getRect(
          find.descendant(of: title, matching: find.byType(Text)).first,
        );
        expect(
          (usage.center.dx - (name.right + badge.left) / 2).abs(),
          lessThan(1),
        );
        expect(own.left - badge.right, inInclusiveRange(-0.5, 8));
        expect(
          menus.where((m) => (m.left - own.left).abs() < 0.5).length,
          greaterThan(1),
        );

        // Subagents compact symbol + count shown on agent:a only.
        expect(find.byKey(const ValueKey('subagents-a')), findsOneWidget);
        expect(find.byKey(const ValueKey('subagents-b')), findsNothing);
        expect(find.byIcon(Icons.account_tree_outlined), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('subagents-a')));
        await tester.pump();
        expect(subagents, ['a']);

        // Details symbol replaces open_in_new.
        expect(find.byIcon(Icons.open_in_new), findsNothing);
        expect(find.byIcon(Icons.info_outline), findsWidgets);
        await tester.tap(find.byKey(const ValueKey('details-agent:a')));
        await tester.pump();
        expect(opened.single['id'], 'agent:a');

        // Network traffic symbol shows current in/out rate in tooltip and opens dialog.
        expect(find.byKey(const ValueKey('traffic-a')), findsOneWidget);
        expect(find.byKey(const ValueKey('traffic-b')), findsNothing);
        expect(
          find.byTooltip(
            'Network: ↓ 2.0 KB/s ↑ 512 B/s. Click for its network statistics.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('traffic-a')));
        await tester.pumpAndSettle();
        expect(find.byType(AgentTrafficDialog), findsOneWidget);
        expect(find.text('In: 10.0 KB (2.0 KB/s)'), findsOneWidget);
        expect(find.text('Out: 4.0 KB (512 B/s)'), findsOneWidget);
        expect(
          find.text('Anthropic API · Online API · ↓ 8.0 KB ↑ 2.0 KB (2)'),
          findsOneWidget,
        );
        expect(find.text('claude · ↓ 8.0 KB ↑ 2.0 KB'), findsOneWidget);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets('+ back to 100 % is a zoom, not a fit', (tester) async {
      final controller = TransformationController();
      addTearDown(controller.dispose);
      await mount(
        tester,
        edits: [],
        controller: controller,
        size: const Size(1000, 800),
      );
      await tester.pump();
      controller.value = Matrix4.diagonal3Values(.8, .8, 1);
      zoomMap(controller, 1.25);
      await tester.pump();
      await tester.pump();
      expect(controller.value.entry(0, 0), closeTo(1, .001));
    });

    testWidgets(
      'wheel zoom and resize retain the panned centre, Fit shows all cards',
      (tester) async {
        final controller = TransformationController();
        addTearDown(controller.dispose);
        await mount(
          tester,
          edits: [],
          controller: controller,
          size: const Size(850, 480),
        );
        await tester.pump();
        final viewer = find.byType(InteractiveViewer);
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          mouse.hover(tester.getTopLeft(viewer) + const Offset(64, 75)),
        );
        double scale() => controller.value.entry(0, 0);
        Offset centre() =>
            controller.toScene(tester.getSize(viewer).center(Offset.zero));
        Future<void> wheel(double dy) async {
          await tester.sendEventToBinding(mouse.scroll(Offset(0, dy)));
          await tester.pump();
        }

        final fit = scale();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await wheel(-100);
        expect(scale(), closeTo(fit * 1.25, .0001));
        await wheel(100);
        expect(scale(), closeTo(fit, .0001));
        zoomMap(controller, 1.5 / scale());
        scrollMap(controller, const Offset(25, 36));
        final point = centre();
        await wheel(-100);
        expect(scale(), closeTo(1.875, .0001));
        expect((centre() - point).distance, lessThan(.01));
        await wheel(100);
        expect((centre() - point).distance, lessThan(.01));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await wheel(24);
        expect(scale(), closeTo(1.5, .001));
        expect(centre().dy, closeTo(point.dy + 16, .01));
        await wheel(-24);
        tester.view.physicalSize = const Size(680, 400);
        await tester.pumpAndSettle();
        expect(scale(), closeTo(1.2, .001));
        expect((centre() - point).distance, lessThan(.01));
        await tester.tap(find.byKey(const ValueKey('map-zoom-fit')));
        await tester.pumpAndSettle();
        final frame = mapFrame[controller]!;
        expect(centre(), within(distance: .01, from: frame.bounds.center));
        expect(scale() * frame.bounds.width, lessThan(frame.viewport.width));
        expect(scale() * frame.bounds.height, lessThan(frame.viewport.height));
      },
    );

    testWidgets(
      'wheel zoom preference swaps Ctrl and plain wheel on long maps',
      (tester) async {
        final controller = TransformationController();
        addTearDown(controller.dispose);
        await mount(
          tester,
          edits: [],
          controller: controller,
          saved: const {'wheel_zoom': true},
          size: const Size(850, 400),
        );
        await tester.pump();
        zoomMap(controller, 1.25 / controller.value.entry(0, 0));
        final mouse = TestPointer(3, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          mouse.hover(tester.getCenter(find.byType(InteractiveViewer))),
        );
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
        await tester.pump();
        expect(controller.value.entry(0, 0), closeTo(1.5625, .001));
        final y = controller.value.getTranslation().y;
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(controller.value.entry(0, 0), closeTo(1.5625, .001));
        expect(controller.value.getTranslation().y, closeTo(y - 40, .01));
      },
    );

    testWidgets(
      'column cards align at 266 px with 12 px vertical gaps, and narrow bar neither overflows nor jumps the board',
      (tester) async {
        for (final smart in [false, true]) {
          tester.view.physicalSize = const Size(1500, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final g = fixtureGraph();
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: MapEditor(
                  graph: g,
                  saved: const {},
                  onEdit: (_) async {},
                  tr: (s) => s,
                  smartCards: smart,
                  groups: MapGroup.fromGraph(g, const [
                    'MCP servers and skills',
                    'Agents',
                    'Providers',
                    'Models',
                  ]),
                ),
              ),
            ),
          );
          await tester.pump();
          final groupCards = find.byType(MapGroupCard);
          expect(groupCards, findsNWidgets(4));
          for (var col = 0; col < 4; col++) {
            final groupPos = tester.widget<Positioned>(
              find
                  .ancestor(
                    of: groupCards.at(col),
                    matching: find.byType(Positioned),
                  )
                  .first,
            );
            expect(groupPos.left, 17.0 + col * 400);
            expect(groupPos.top, 8);
            expect(groupPos.width, 266);
            expect(groupPos.height, 86);
            expect(
              tester
                  .getSize(
                    find.descendant(
                      of: groupCards.at(col),
                      matching: find.byType(Card),
                    ),
                  )
                  .width,
              266,
            );
          }
          final agentsHeader = tester.widget<Positioned>(
            find
                .ancestor(
                  of: find.text('Online agents'),
                  matching: find.byType(Positioned),
                )
                .first,
          );
          expect(agentsHeader.left, 417);
          expect(agentsHeader.width, 266);
          if (smart) {
            final smartPos = tester.widget<Positioned>(
              find
                  .ancestor(
                    of: find.byKey(const ValueKey('smart-card-agents')),
                    matching: find.byType(Positioned),
                  )
                  .first,
            );
            expect(smartPos.left, 417);
            expect(smartPos.top, 106); // 8 + 86 + 12
            expect(smartPos.width, 266);
            expect(agentsHeader.top, 156); // 106 + 38 + 12
          } else {
            expect(agentsHeader.top, 106); // 8 + 86 + 12
          }
        }

        // A column change restores Fit,
        // and user zoom survives remounting (e.g. opening Settings and back)
        // while re-clamping when zoomed out or when content shrinks.
        final controller = TransformationController();
        addTearDown(controller.dispose);
        var showMap = true;
        var layers = const [
          'agents',
          'online',
          'local',
          'models',
          'mcp',
          'skills',
        ];
        late StateSetter rebuild;
        tester.view.physicalSize = const Size(1500, 400);
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  if (!showMap) return const SizedBox.shrink();
                  return MapEditor(
                    graph: fixtureGraph(),
                    saved: const {},
                    onEdit: (_) async {},
                    tr: (s) => s,
                    controller: controller,
                    layers: layers,
                    onLayers: (next) => setState(() => layers = next),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();
        final mouse = TestPointer(2, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(
          mouse.hover(tester.getCenter(find.byType(InteractiveViewer))),
        );
        zoomMap(controller, 1.5 / controller.value.entry(0, 0));
        await tester.pump();
        rebuild(
          () => layers = const ['agents', 'online', 'local', 'mcp', 'skills'],
        );
        await tester.pumpAndSettle();
        final fitted = controller.value.entry(0, 0);
        expect(fitted, lessThan(1));
        expect(mapUserZoomed[controller], isFalse);

        // Manual zoom survives a remount. Ctrl+0 also works while away.
        zoomMap(controller, 1.25 / fitted);
        await tester.pump();
        expect(controller.value.entry(0, 0), 1.25);
        rebuild(() => showMap = false);
        await tester.pump();
        rebuild(() => showMap = true);
        await tester.pump();
        await tester.pump();
        expect(controller.value.entry(0, 0), 1.25);
        rebuild(() => showMap = false);
        await tester.pump();
        // Changing filters in Settings while the map is away also refits.
        final previousLayers = layers;
        layers = [...layers, 'models'];
        rebuild(() => showMap = true);
        await tester.pumpAndSettle();
        expect(mapUserZoomed[controller], isFalse);
        expect(controller.value.entry(0, 0), lessThan(1));
        rebuild(() => layers = previousLayers);
        await tester.pumpAndSettle();
        zoomMap(controller, 1.25 / fitted);
        rebuild(() => showMap = false);
        await tester.pump();
        zoomMap(controller, 0);
        rebuild(() => showMap = true);
        await tester.pump();
        await tester.pump();
        expect(controller.value.entry(0, 0), fitted);
        zoomMap(controller, 1.25 / fitted);
        await tester.pump();

        // When scrolled far down at high zoom, zooming out re-clamps y.
        scrollMap(controller, const Offset(0, 2000));
        await tester.pump();
        final deepY = controller.value.getTranslation().y;
        zoomMap(controller, .5);
        await tester.pump();
        expect(controller.value.getTranslation().y, greaterThan(deepY));
        zoomMap(controller, 0);
        await tester.pump();
        await tester.pump();

        // At 500 px wide, starting a connection move shows Cancel + Disconnect
        // without overflowing or shifting the board vertically, and keeps
        // MapZoomControl inside the window at the right edge.
        tester.view.physicalSize = const Size(500, 700);
        await tester.pump();
        await tester.pump();
        final zoomRect = tester.getRect(find.byType(MapZoomControl));
        expect(zoomRect.left, greaterThanOrEqualTo(0));
        expect(zoomRect.right, 500 - 12);
        final boardTopBefore = tester
            .getTopLeft(find.byType(InteractiveViewer))
            .dy;
        await tester.tap(find.text('agent:a'));
        await tester.pumpAndSettle();
        final hook = find
            .byTooltip(
              'Move this connection to another compatible box, or to empty space to disconnect.',
            )
            .first;
        await tester.tap(hook);
        await tester.pump();
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Disconnect'), findsOneWidget);
        expect(tester.getRect(find.byType(MapZoomControl)).right, 500 - 12);
        expect(
          tester.getTopLeft(find.byType(InteractiveViewer)).dy,
          boardTopBefore,
        );
        expect(tester.takeException(), isNull);

        // Scrolling the mouse wheel over an open overflowing smart card
        // scrolls the card itself without scrolling the map underneath.
        await mount(
          tester,
          edits: [],
          smartCards: true,
          controller: controller,
          size: const Size(1500, 500),
        );
        await tester.pump();
        zoomMap(controller, 0);
        await tester.pump();
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('smart-card-agents')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField),
          List.generate(20, (i) => 'line $i').join('\n'),
        );
        await tester.pump();
        final beforeScroll = controller.value.clone();
        final cardScroll = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const ValueKey('smart-card-agents')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        cardScroll.position.jumpTo(20);
        await tester.pump();
        await tester.sendEventToBinding(
          mouse.hover(tester.getCenter(find.byType(TextField))),
        );
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, -10)));
        await tester.pump();
        expect(controller.value, beforeScroll);

        // Narrowing keeps the selected Models smart card and its draft.
        var smartLayers = const [
          'agents',
          'online',
          'local',
          'models',
          'mcp',
          'skills',
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => MapEditor(
                  graph: fixtureGraph(),
                  saved: const {},
                  onEdit: (_) async {},
                  tr: (s) => s,
                  smartCards: true,
                  smartHelpers: const [
                    {
                      'command': 'local-helper',
                      'name': 'Local helper',
                      'local': true,
                    },
                  ],
                  layers: smartLayers,
                  onLayers: (next) => setState(() => smartLayers = next),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('smart-card-models')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'keep this prompt');
        await tester.pump();
        tester.view.physicalSize = const Size(1000, 700);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<MapSmartCard>(
                find.byKey(const ValueKey('smart-card-models')),
              )
              .open,
          isTrue,
        );
        expect(find.text('keep this prompt'), findsOneWidget);
        tester.view.physicalSize = const Size(1500, 700);
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('smart-back')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('map-column-3')));
        await tester.pump();
        expect(find.byKey(const ValueKey('smart-card-models')), findsNothing);
        tester
            .widget<MapSmartCard>(
              find.byKey(const ValueKey('smart-card-agents')),
            )
            .onMoveToColumn!('models', 'keep this prompt');
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<MapSmartCard>(
                find.byKey(const ValueKey('smart-card-models')),
              )
              .open,
          isTrue,
        );
        expect(find.text('keep this prompt'), findsOneWidget);

        // AgentMap (System Map path) saves the post-scroll and post-zoom
        // transform via onViewChanged and re-clamps when zooming out.
        final sysController = TransformationController();
        addTearDown(sysController.dispose);
        final savedMatrices = <Matrix4>[];
        tester.view.physicalSize = const Size(660, 500);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AgentMap(
                graph: fixtureGraph(),
                onAgent: (_) {},
                tr: (s) => s,
                controller: sysController,
                onViewChanged: () =>
                    savedMatrices.add(sysController.value.clone()),
              ),
            ),
          ),
        );
        await tester.pump();
        // Zoom in from the initial width fit before panning.
        zoomMap(sysController, 2.5);
        await tester.pump();
        await tester.sendEventToBinding(
          mouse.hover(tester.getCenter(find.byType(InteractiveViewer))),
        );
        await tester.sendEventToBinding(mouse.scroll(const Offset(800, 0)));
        await tester.pump();
        expect(sysController.value.getTranslation().x, lessThan(-500));
        expect(savedMatrices.last, sysController.value);
        savedMatrices.clear();
        zoomMap(sysController, .3);
        await tester.pump();
        final frame = mapFrame[sysController]!;
        expect(
          sysController.toScene(frame.viewport.center(Offset.zero)),
          within(distance: .01, from: frame.bounds.center),
        );
        expect(savedMatrices.last, sysController.value);
      },
    );

    testWidgets(
      'smart card status symbol opens column status list, Ask AI switches to prompt, and no-helper state shows Get started',
      (tester) async {
        final actions = <List<String>>[];
        final status = SmartStatusData(
          report: const {
            'error': 1,
            'hint': 1,
            'areas': [
              {
                'key': 'agents',
                'title': 'Agents',
                'findings': [
                  {
                    'level': 'error',
                    'column': 'agents',
                    'title': 'Pi: Not signed in',
                    'text': 'Sign in: pi login',
                    'action': ['details', 'pi'],
                  },
                ],
              },
              {
                'key': 'local',
                'title': 'Local LLMs',
                'findings': [
                  {
                    'level': 'hint',
                    'column': 'models',
                    'title': 'llama.cpp has no models yet',
                    'text': 'Download a model.',
                    'action': ['models', 'llamacpp'],
                  },
                ],
              },
            ],
            'uses': [],
          },
          onAction: actions.add,
        );
        await mount(
          tester,
          edits: [],
          smartCards: true,
          smartHelpers: const [],
          smartStatus: status,
        );
        await tester.pump();

        // Clicking the status symbol on Agents opens the card on its status list.
        await tester.tap(find.byKey(const ValueKey('smart-status-agents')));
        await tester.pumpAndSettle();
        expect(find.text('Pi: Not signed in'), findsOneWidget);
        expect(find.text('llama.cpp has no models yet'), findsNothing);
        await tester.tap(find.widgetWithText(OutlinedButton, 'Details'));
        await tester.pump();
        expect(actions.single, ['details', 'pi']);

        // Re-open Agents on status and click Ask AI on the finding: switches to prompt.
        await tester.tap(find.byKey(const ValueKey('smart-status-agents')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('smart-ask-finding-Pi: Not signed in')),
        );
        await tester.pumpAndSettle();
        expect(find.text('No AI helper is set up yet.'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.widgetWithText(OutlinedButton, 'Get started'));
        await tester.pump();
        expect(actions.last, ['firstagent']);

        // Clicking the status symbol on MCP (no open items) shows the one-line Nothing to fix.
        await tester.tap(find.byKey(const ValueKey('smart-status-mcp')));
        await tester.pumpAndSettle();
        expect(find.text('Nothing to fix.'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('smart-status-ask')));
        await tester.pumpAndSettle();
        expect(find.text('No AI helper is set up yet.'), findsOneWidget);
      },
    );
  });

  testWidgets(
    'task 068: an update badge on the box and its update items first',
    (tester) async {
      final graph = <String, dynamic>{
        ...fixtureGraph(),
        'update_badges': {
          'agent:a': [
            {'kind': 'program', 'version': '2.1', 'ai': true},
            {'kind': 'addon', 'version': '0.15.0'},
          ],
          'mcp:c': [
            {'kind': 'mcp', 'version': '1.5', 'ai': false, 'on_pc': true},
          ],
        },
      };
      final asked = <(String, String)>[];
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MapEditor(
              graph: graph,
              saved: const {},
              onEdit: (_) async {},
              tr: (s) => s,
              onMenu: (_, _) {},
              onUpdate: (node, action) => asked.add(('${node['id']}', action)),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('update-badge')), findsNWidgets(2));
      expect(find.text('2.1'), findsOneWidget);
      expect(find.text('1.5'), findsOneWidget);
      Finder menuOf(String label) => find.descendant(
        of: find
            .ancestor(of: find.text(label), matching: find.byType(Row))
            .first,
        matching: find.byType(PopupMenuButton<String>),
      );
      for (final item in [
        'Update with AI…',
        'Update now',
        'Update add-on to {0}'.replaceAll('{0}', '0.15.0'),
      ]) {
        await tester.tap(menuOf('agent:a'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(item).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(menuOf('mcp:c'));
      await tester.pumpAndSettle();
      // No helper for AI: only the version already on this PC.
      expect(find.text('Update with AI…'), findsNothing);
      await tester.tap(find.text('Use the new version…').last);
      await tester.pumpAndSettle();
      // A box without an update has none of the items.
      await tester.tap(menuOf('agent:b'));
      await tester.pumpAndSettle();
      expect(find.text('Update now'), findsNothing);
      expect(asked, [
        ('agent:a', 'update_ai'),
        ('agent:a', 'update_now'),
        ('agent:a', 'update_addon'),
        ('mcp:c', 'update_use'),
      ]);
      expect(tester.takeException(), isNull);
    },
  );
}
