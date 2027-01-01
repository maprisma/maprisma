import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/agent_map.dart';
import 'package:maprisma/map_3d.dart';
import 'package:maprisma/map_editor.dart';
import 'package:maprisma/map_groups.dart';
import 'package:maprisma/map_lights.dart';

import 'map_layout_test.dart' show fixtureGraph;

class _RecordingCanvas implements Canvas {
  int paths = 0;
  int lines = 0;
  int circles = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final m = invocation.memberName;
    if (m == #drawPath) paths++;
    if (m == #drawLine) lines++;
    if (m == #drawCircle) circles++;
    return null;
  }
}

void checkBlocks(WidgetTester tester, bool cards, bool groups) {
  final headers = find.descendant(
    of: find.byType(MapGroupCard),
    matching: find.byType(Map3dBlock),
  );
  final groupBlocks = tester.widgetList<Map3dBlock>(headers).toSet();
  final nodes = tester
      .widgetList<Map3dBlock>(find.byType(Map3dBlock))
      .toSet()
      .difference(groupBlocks);
  expect(groupBlocks, isNotEmpty);
  expect(nodes, isNotEmpty);
  expect(groupBlocks.map((b) => b.enabled), everyElement(groups));
  expect(nodes.map((b) => b.enabled), everyElement(cards));
}

void main() {
  test('map3dEnabled defaults to true and respects three_d: false', () {
    expect(map3dEnabled(null), isTrue);
    expect(map3dEnabled(const {}), isTrue);
    expect(map3dEnabled(const {'three_d': true}), isTrue);
    expect(map3dEnabled(const {'three_d': false}), isFalse);
  });

  test(
    'map3dColumnDepth tiers Agents proudest above Providers and outer columns',
    () {
      final mcp = map3dColumnDepth(0);
      final agents = map3dColumnDepth(1);
      final providers = map3dColumnDepth(2);
      final models = map3dColumnDepth(3);
      expect(agents.distance, greaterThan(providers.distance));
      expect(providers.distance, greaterThan(mcp.distance));
      expect(mcp, models);
    },
  );

  test(
    'extrudedMapWalls produces bounded non-empty paths for rounded and square corners',
    () {
      const rect = Rect.fromLTWH(20, 40, 240, 88);
      const depth = Offset(5, 7);

      final rounded = extrudedMapWalls(rect, 12, depth);
      expect(rounded.rightWall.getBounds().isEmpty, isFalse);
      expect(rounded.bottomWall.getBounds().isEmpty, isFalse);
      expect(
        rounded.rightWall.getBounds().right,
        closeTo(rect.right + depth.dx, 0.5),
      );
      expect(
        rounded.bottomWall.getBounds().bottom,
        closeTo(rect.bottom + depth.dy, 0.5),
      );

      final square = extrudedMapWalls(rect, 0, depth);
      expect(
        square.rightWall.getBounds(),
        const Rect.fromLTRB(260, 40, 265, 135),
      );
      expect(
        square.bottomWall.getBounds(),
        const Rect.fromLTRB(20, 128, 265, 135),
      );
      expect(square.creaseStart, const Offset(260, 128));
      expect(square.creaseEnd, const Offset(265, 135));
    },
  );

  testWidgets(
    'MapEditor toggles between 3D layout and flat map while staying interactive',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final graph = fixtureGraph(active: true);
      final groups = MapGroup.fromGraph(graph, const [
        'MCP servers and skills',
        'Agents',
        'Providers',
        'Models',
      ]);
      final edits = <Map<String, dynamic>>[];

      CustomPainter mapPainter() => tester
          .widget<CustomPaint>(
            find.byWidgetPredicate(
              (w) =>
                  w is CustomPaint &&
                  w.painter.runtimeType.toString() == '_MapPaint',
            ),
          )
          .painter!;

      ui.Image? lightSprite() =>
          (tester
                          .widget<CustomPaint>(
                            find
                                .descendant(
                                  of: find.byType(MapLightLayer),
                                  matching: find.byType(CustomPaint),
                                )
                                .first,
                          )
                          .painter
                      as dynamic)
                  .sprite
              as ui.Image?;

      Widget buildEditor(Map<String, dynamic> saved) => MaterialApp(
        home: Scaffold(
          body: MapEditor(
            graph: graph,
            saved: saved,
            groups: groups,
            onEdit: (e) async => edits.add(e),
            tr: (s) => s,
          ),
        ),
      );

      // Default (three_d unset): 3D stage, walls, cables, blocks and 48x48 orb sprite.
      await tester.pumpWidget(buildEditor(const {}));
      await tester.pump();

      final canvas3d = _RecordingCanvas();
      mapPainter().paint(canvas3d, const Size(1600, 900));
      expect(
        canvas3d.lines,
        greaterThan(10),
      ); // 3D stage perspective grid + wall creases
      expect(canvas3d.circles, greaterThan(0)); // 3D cable socket ports
      expect(lightSprite()?.width, 48);
      expect(
        find
            .descendant(
              of: find.byType(Map3dBlock),
              matching: find.byType(CustomPaint),
            )
            .evaluate()
            .where(
              (e) =>
                  (e.widget as CustomPaint).painter.runtimeType.toString() ==
                  '_Map3dBlockBackPainter',
            ),
        isNotEmpty,
      );

      // Changing either type of card leaves the cables and moving lights intact.
      for (final (cards, groups) in [
        (false, true),
        (true, false),
        (false, false),
        (true, true),
      ]) {
        await tester.pumpWidget(
          buildEditor({'three_d_cards': cards, 'three_d_group_cards': groups}),
        );
        await tester.pump();
        checkBlocks(tester, cards, groups);
        for (final id in ['agent:b', 'runtime:s']) {
          final node = find.byKey(ValueKey('map-node-$id'));
          final menu = find.descendant(
            of: node,
            matching: find.byType(PopupMenuButton<String>),
          );
          final pin = find.byKey(ValueKey('pin-$id'));
          final face = tester.renderObject<RenderBox>(
            find.ancestor(of: pin, matching: find.byType(Stack)).first,
          );
          Offset iconCenter(Finder button) => face.globalToLocal(
            tester.getCenter(
              find.descendant(of: button, matching: find.byType(Icon)),
            ),
          );
          final pinCenter = iconCenter(pin);
          final menuCenter = iconCenter(menu);
          expect(face.size.width - pinCenter.dx, closeTo(13, .01));
          expect(menuCenter.dx, closeTo(pinCenter.dx, .01));
          expect(menuCenter.dy, lessThan(pinCenter.dy));
          expect(tester.getSize(menu).width, greaterThanOrEqualTo(40));
        }
        final canvas = _RecordingCanvas();
        mapPainter().paint(canvas, const Size(1600, 900));
        expect(canvas.circles, canvas3d.circles);
        expect(
          canvas.lines,
          groups ? equals(canvas3d.lines) : lessThan(canvas3d.lines),
        );
        expect(canvas.lines, greaterThan(10));
        final lights = tester.widget<MapLightLayer>(
          find.byType(MapLightLayer).first,
        );
        expect(lights.threeD, isTrue);
        expect(lightSprite()?.width, 48);
        final phase = lights.clock.value;
        await tester.pump(const Duration(milliseconds: 100));
        expect(lights.clock.value, isNot(phase));
      }

      // Box selection and connection gestures stay pixel-accurate in 3D mode.
      await tester.tap(find.text('agent:b'));
      await tester.pump();
      final drag = await tester.startGesture(
        tester.getCenter(find.text('agent:b')),
      );
      await drag.moveTo(tester.getCenter(find.text('runtime:s')));
      await tester.pump();
      await drag.up();
      await tester.pump();
      expect(edits, isNotEmpty);

      // Disabled (three_d: false): flat map without stage grid, sockets or 3D block painters.
      await tester.pumpWidget(buildEditor(const {'three_d': false}));
      await tester.pump();

      final canvasFlat = _RecordingCanvas();
      mapPainter().paint(canvasFlat, const Size(1600, 900));
      expect(canvasFlat.lines, 0);
      expect(canvasFlat.circles, 0);
      expect(canvasFlat.paths, lessThan(canvas3d.paths));
      expect(lightSprite()?.width, 32);
      expect(
        find
            .descendant(
              of: find.byType(Map3dBlock),
              matching: find.byType(CustomPaint),
            )
            .evaluate()
            .where(
              (e) =>
                  (e.widget as CustomPaint).painter.runtimeType.toString() ==
                  '_Map3dBlockBackPainter',
            ),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('card hover follows one icon without moving it (dark=$dark)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final graph = fixtureGraph(active: true);
      Widget editor({bool? hover, String? color, Color? border}) => MaterialApp(
        themeAnimationDuration: Duration.zero,
        theme: ThemeData(
          platform: TargetPlatform.windows,
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: dark ? Brightness.dark : Brightness.light,
          ).copyWith(outlineVariant: border),
        ),
        home: Scaffold(
          body: MapEditor(
            graph: graph,
            saved: {
              'three_d_cards': !dark,
              'three_d_group_cards': !dark,
              'hover_icons': ?hover,
              'hover_color': ?color,
            },
            groups: MapGroup.fromGraph(graph, const [
              'Tools',
              'Agents',
              'Providers',
              'Models',
            ]),
            tr: (s) => s,
            controls: (_) => Row(
              children: [
                IconButton(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 26,
                    minHeight: 24,
                  ),
                  onPressed: () {},
                  icon: const Icon(Icons.play_arrow, size: 16),
                ),
              ],
            ),
            onEdit: (_) async {},
          ),
        ),
      );
      await tester.pumpWidget(editor());
      await tester.pump();
      final node = find.byKey(const ValueKey('map-node-agent:a'));
      final pin = find.byKey(const ValueKey('pin-agent:a'));
      final face = find.ancestor(of: pin, matching: find.byType(Stack)).first;
      final bounds = tester.getRect(face);
      Finder disc(int rgb) => find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle &&
            (w.decoration as BoxDecoration).color?.toARGB32() == rgb,
      );
      final circle = disc(0xffbdbdbd);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      expect(circle, findsNothing);
      Finder inside(Finder parent, Finder target) =>
          find.descendant(of: parent, matching: target);
      for (final icon in [
        inside(node, find.byIcon(Icons.drag_handle)),
        inside(node, find.byIcon(Icons.info_outline)),
        inside(
          inside(node, find.byType(PopupMenuButton<String>)),
          find.byType(Icon),
        ),
        inside(pin, find.byType(Icon)),
        inside(node, find.byIcon(Icons.play_arrow)),
        find.byIcon(Icons.expand_more).first,
        find.byIcon(Icons.filter_alt_off_outlined).first,
        find.byIcon(Icons.drag_indicator).first,
        find.byIcon(Icons.sort).first,
        find.byIcon(Icons.extension_outlined).first,
      ]) {
        final center = tester.getCenter(icon);
        await mouse.moveTo(center);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(circle, findsOneWidget, reason: icon.toString());
        expect(tester.getCenter(circle), center);
        expect(
          find.ancestor(of: icon, matching: find.byType(ColorFiltered)),
          dark ? findsOneWidget : findsNothing,
        );
        expect(tester.getCenter(icon), center);
        // A popup can otherwise paint a second fill across the entire button.
        final button = find.ancestor(
          of: icon,
          matching: find.byType(IconButton),
        );
        if (button.evaluate().isNotEmpty) {
          final ink = tester.widget<InkWell>(
            inside(button, find.byType(InkWell)),
          );
          expect(
            ink.overlayColor?.resolve({WidgetState.hovered}),
            Colors.transparent,
          );
        }
        expect(
          (tester.widget<DecoratedBox>(circle).decoration as BoxDecoration)
              .border,
          isNull,
        );
        if (bounds.contains(center)) {
          final rect = tester.getRect(circle);
          expect(
            bounds.contains(rect.topLeft) && bounds.contains(rect.bottomRight),
            isTrue,
          );
        }
      }
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(circle, findsNothing);

      // Old layouts default on. Disabling restores normal button feedback,
      // and the grips lose their circles too.
      await tester.pumpWidget(editor(hover: false));
      for (final target in [
        inside(node, find.byIcon(Icons.drag_handle)),
        inside(pin, find.byType(Icon)),
      ]) {
        await mouse.moveTo(tester.getCenter(target));
        await tester.pump();
        expect(circle, findsNothing);
      }
      await tester.pumpWidget(editor(hover: true));
      await tester.pump();
      expect(circle, findsOneWidget);
      // The stationary pointer should see the same opaque RGB as the window.
      for (final border in [0x44345678, 0xffe6e2d9]) {
        await tester.pumpWidget(
          editor(color: 'theme:window', border: Color(border)),
        );
        await tester.pump();
        expect(disc(0xff000000 | border), findsOneWidget);
        expect(circle, findsNothing);
        await tester.pumpWidget(
          editor(color: '#3912bc', border: Color(border)),
        );
        await tester.pump();
        expect(disc(0xff3912bc), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('AgentMap read-only board honors savedLayout three_d setting', (
    tester,
  ) async {
    final graph = fixtureGraph();
    Widget board(Map<String, dynamic> saved) => MaterialApp(
      home: Scaffold(
        body: AgentMap(
          graph: graph,
          savedLayout: saved,
          groups: MapGroup.fromGraph(graph, const [
            'Tools',
            'Agents',
            'Providers',
            'Models',
          ]),
          onAgent: (_) {},
          tr: (s) => s,
        ),
      ),
    );

    await tester.pumpWidget(board(const {}));
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_Map3dBlockBackPainter',
      ),
      findsWidgets,
    );

    await tester.pumpWidget(board(const {'three_d_cards': false}));
    await tester.pump();
    checkBlocks(tester, false, true);
    await tester.pumpWidget(board(const {'three_d_group_cards': false}));
    await tester.pump();
    checkBlocks(tester, true, false);
    await tester.pumpWidget(
      board(const {
        'three_d': false,
        'three_d_group_cards': true,
        'three_d_cards': true,
      }),
    );
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter.runtimeType.toString() == '_Map3dBlockBackPainter',
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
