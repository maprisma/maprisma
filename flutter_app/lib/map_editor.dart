import 'dart:async' show FutureOr, unawaited;

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core_client.g.dart';
import 'map_3d.dart';
import 'map_groups.dart';
import 'map_icon_hover.dart';
import 'map_layout.dart';
import 'map_zoom.dart';
import 'map_lights.dart';
import 'map_smart_card.dart';
import 'map_static_cache.dart';
import 'app_theme.dart' show cornerSizes, corners;
import 'map_snapshot.dart';

/// The map's columns: the map_layers each stands for, and its filter label.
const mapColumnLayers = [
  ['mcp', 'skills'],
  ['agents'],
  ['online', 'local'],
  ['models'],
];
const mapColumnNames = ['MCP servers', 'Agents', 'Providers', 'Models'];

/// The editable canvas keeps its topology separate from gesture and ticker state.
class MapEditor extends StatefulWidget {
  const MapEditor({
    this.layers,
    this.onLayers,
    this.focused,
    this.reveal,
    this.onRevealed,
    this.usedIn = const {},
    this.onUsedIn,
    super.key,
    required this.graph,
    required this.saved,
    required this.onEdit,
    required this.tr,
    this.onLayout,
    this.controller,
    this.groups,
    this.onExpandGroup,
    this.onAdd,
    this.onMissing,
    this.onOpen,
    this.onMenu,
    this.onAsk,
    this.onUpdate,
    this.animate = 'all',
    this.lightFps = 20,
    this.selection,
    this.onSubagents,
    this.controls,
    this.staticState,
    this.lightStyle = defaultMapLightStyle,
    this.smartCards = false,
    this.smartAskColumns,
    this.onSmartProvider,
    this.onSmartTask,
    this.smartHelpers = const [],
    this.client,
    this.onSmartApplied,
    this.smartStatus,
    this.smartStatusTarget,
  });
  final Object? staticState;
  final MapLightStyle lightStyle;
  final bool smartCards;

  /// The columns whose helper takes requests; null: all.
  final Set<String>? smartAskColumns;

  /// A provider step the helper proposed and the user chose.
  final void Function(String step, String key, String name)? onSmartProvider;
  final ValueChanged<Map<String, dynamic>>? onSmartTask;
  final List<Map<String, dynamic>> smartHelpers;
  final CoreClient? client;
  final ValueChanged<Map<String, dynamic>>? onSmartApplied;
  final SmartStatusData? smartStatus;
  final (int, String)? smartStatusTarget;
  final Set<String>? selection;
  final ValueChanged<String>? onSubagents;
  final Widget Function(Map<String, dynamic>)? controls;
  final Map<String, dynamic> graph, saved;
  final Future<void> Function(Map<String, dynamic>) onEdit;
  final ValueChanged<Map<String, dynamic>>? onLayout;
  final String Function(String) tr;
  final TransformationController? controller;
  final List<MapGroup>? groups;
  final ValueChanged<int>? onExpandGroup;

  /// An add card at the end of a card: what it adds ('mcp', 'skills',
  /// 'model') and, for a model, the local LLM serving that folder.
  final void Function(String kind, String target)? onAdd;

  /// A missing program's card at the end of an agents or providers card: 'install',
  /// 'details' (its add-on) or 'off' (switch the add-on off).
  final void Function(BuildContext, String action, Map<String, dynamic>)?
  onMissing;
  final ValueChanged<Map<String, dynamic>>? onOpen;
  final void Function(BuildContext, Map<String, dynamic>)? onMenu;
  final ValueChanged<Map<String, dynamic>>? onAsk;

  /// A box's update item (task 068: update_ai, update_now, update_use,
  /// update_addon), for the graph's update_badges.
  final void Function(Map<String, dynamic> node, String action)? onUpdate;
  final String animate;
  final int lightFps;

  /// The column filters above the map. A null selection shows all columns.
  final List<String>? layers;
  final FutureOr<void> Function(List<String>)? onLayers;

  /// A box marked for a while (Show on map, task 091).
  final String? focused;

  /// A box to pan into view once; [onRevealed] says whether it is on the
  /// map. Temporary: no layout, pin or saved view is written.
  final String? reveal;
  final ValueChanged<bool>? onRevealed;

  /// Projects naming an agent (`by_agent`, by command) and the way to them.
  final Map<String, int> usedIn;
  final ValueChanged<String>? onUsedIn;
  @override
  State<MapEditor> createState() => _MapEditorState();
}

class _FitState {
  _FitState(this.layers);

  // Settings can change the selection while the editor is unmounted.
  List<String>? layers;
  double? scale;

  int handledStatusToken = 0;
}

final _fitStates = Expando<_FitState>('mapFitState');

class _MapEditorState extends State<MapEditor>
    with SingleTickerProviderStateMixin {
  final _board = GlobalKey(), _viewport = GlobalKey();
  final _ownTransform = TransformationController();
  TransformationController get _transform => widget.controller ?? _ownTransform;

  /// Resizing preserves the user's chosen span. Ctrl+0 fits all shown columns.
  /// Stored on the controller so opening another view and coming back keeps
  /// the user's zoom.
  _FitState get _fitState =>
      _fitStates[_transform] ??= _FitState(widget.layers);
  bool get _userZoomed => mapUserZoomed[_transform] == true;
  set _userZoomed(bool value) => mapUserZoomed[_transform] = value;
  bool _fitting = false;

  List<int> _shownColumns = const [0, 1, 2, 3];

  /// The map's width on screen and in scene coordinates: the shown columns
  /// grow to fill the free space and are centred in it. Only with the column
  /// filter (the app's own map).
  double _viewportWidth = 0;
  int _detailLevel = 1;
  bool _menuOpen = false;
  final _focusedBoxes = <String>{};
  Map<String, MapCardLayout>? _deferredOrder;
  bool get _interaction =>
      _hover != null ||
      _source != null ||
      _draggingBox != null ||
      _draggingCard != null ||
      _menuOpen ||
      _focusedBoxes.isNotEmpty;

  void _updateDetailLevel() {
    final scale = _transform.value.entry(0, 0);
    final next = scale < (_detailLevel == 0 ? .78 : .72)
        ? 0
        : scale >= (_detailLevel == 2 ? 1.17 : 1.23)
        ? 2
        : 1;
    if (next != _detailLevel) _renderChange(() => _detailLevel = next);
  }

  List<int> _columnsForSelection() {
    final layers = widget.layers;
    if (layers == null) return const [0, 1, 2, 3];
    return [
      for (var col = 0; col < mapColumnLayers.length; col++)
        if (mapColumnLayers[col].any(layers.contains)) col,
    ];
  }

  Map<String, dynamic> get _shownGraph {
    final graph = widget.graph;
    if (_shownColumns.length == mapColumnLayers.length) return graph;
    final nodes = [
      for (final n in graph['nodes'] as List? ?? const [])
        if (_shownColumns.contains((n as Map)['column'])) n,
    ];
    final ids = {for (final n in nodes) n['id']};
    return {
      ...graph,
      'nodes': nodes,
      'edges': [
        for (final e in graph['edges'] as List? ?? const [])
          if (ids.contains((e as Map)['source']) && ids.contains(e['target']))
            e,
      ],
    };
  }

  void _toggleColumn(int col, bool on) {
    // The core shows MCP servers and skills only with agents, and models
    // only with a provider: those columns go and come with them.
    const needs = {0: 1, 3: 2}, needed = {1: 0, 2: 3};
    final next = {...?(_pendingLayers ?? widget.layers)};
    if (on) {
      next.addAll(mapColumnLayers[col]);
      if (needs[col] case final other?) next.addAll(mapColumnLayers[other]);
    } else {
      next.removeAll(mapColumnLayers[col]);
      if (needed[col] case final other?) {
        next.removeAll(mapColumnLayers[other]);
      }
      _pendingSmartMove = null;
      if (_openSmartColumn == col ||
          (needed[col] != null && _openSmartColumn == needed[col])) {
        _openSmartColumn = null;
      }
    }
    final updated = next.toList();
    setState(() => _pendingLayers = updated);
    final res = widget.onLayers?.call(updated);
    if (res is Future) {
      unawaited(
        res.whenComplete(() {
          if (mounted && _pendingLayers == updated) {
            setState(() {
              _pendingLayers = null;
              _pendingSmartMove = null;
            });
          }
        }),
      );
    }
  }

  void _fit({bool reset = false}) {
    final box = _viewport.currentContext?.findRenderObject() as RenderBox?;
    final layout = _layout;
    if (!mounted || box == null || !box.hasSize || layout == null) return;
    final state = _fitState;
    final selectionChanged = !listEquals(state.layers, widget.layers);
    state.layers = widget.layers;
    _fitting = true;
    frameMap(
      _transform,
      (viewport: box.size, bounds: layout.contentBounds),
      reset: reset || selectionChanged,
      fitHeight: true,
    );
    if (!_userZoomed) state.scale = _transform.value.entry(0, 0);
    _fitting = false;
    _updateDetailLevel();
    if (_pendingSmartPan case final col?) {
      _pendingSmartPan = null;
      if (_openSmartColumn == col) _panSmartCardIntoView(col);
    }
    if (_pendingReveal case final id?) {
      _pendingReveal = null;
      if (widget.reveal == id) widget.onRevealed?.call(_panIntoView(id));
    }
  }

  void _fitAgain() {
    _userZoomed = false;
    _fit(reset: true);
  }

  void _zoomChanged() {
    if (_fitting) return;
    final fitted = _fitState.scale;
    if (fitted != null &&
        (_transform.value.entry(0, 0) - fitted).abs() > .001) {
      _userZoomed = true;
    }
    _fitting = true;
    scrollMap(_transform, Offset.zero);
    _fitting = false;
    _updateDetailLevel();
  }

  late final MapLightClock _phase;
  final _localSelection = <String>{};
  Set<String> get _selected => widget.selection ?? _localSelection;

  /// The clicked line, whose hook shows without a selected box.
  String? _clickedLine;
  String _lineKey(Map edge) =>
      '${edge['kind']}:${edge['source']}>${edge['target']}';
  late Map<String, dynamic> _saved;
  MapLayout? _layout;
  String? _source, _hover, _draggingCard;
  bool _pointerDrawing = false;
  Map<String, dynamic>? _moving;
  Offset? _cursor;
  double? _draggingCardY;
  int? _openSmartColumn;
  List<String>? _pendingLayers;
  (int, String, String)? _pendingSmartMove;
  int? _pendingSmartPan;
  final _smartStatusTokens = <String, int>{};
  final _smartPrompts = <String, String>{};
  // A box dragged inside its card by its grip, and the pointer's y there.
  String? _draggingBox;
  double? _draggingBoxY;
  int _staticRevision = 0;
  @override
  void initState() {
    super.initState();
    _saved = widget.saved;
    _phase = MapLightClock(this);
    mapFrame[_transform] = null;
    _transform.addListener(_zoomChanged);
    mapFit[_transform] = _fitAgain;
    _askReveal();
  }

  /// The box [MapEditor.reveal] names, once: panned into view after the
  /// frame that lays it out.
  String? _revealing;
  String? _pendingReveal;
  void _askReveal() {
    final id = widget.reveal;
    if (id == null || id == _revealing) return;
    _revealing = id;
    // Taken by the next settled fit (scale, viewport and clamping done),
    // so the fit cannot move the box away again.
    _pendingReveal = id;
  }

  /// Pans the box into view (centred when it was outside); false when the
  /// box is not on the map (removed, or its layer hidden).
  bool _panIntoView(String id) {
    final layout = _layout ??= MapLayout(
      _shownGraph,
      _saved,
      smartCards: widget.smartCards,
      columns: _shownColumns,
      viewportWidth: _viewportWidth,
      fullGraph: widget.graph,
      deferredOrder: _deferredOrder,
    );
    final rect = layout.boxes[id];
    if (rect == null) return false;
    final box = _viewport.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return true;
    final visible = Rect.fromPoints(
      _transform.toScene(Offset.zero),
      _transform.toScene(Offset(box.size.width, box.size.height)),
    );
    if (visible.contains(rect.topLeft) && visible.contains(rect.bottomRight)) {
      return true;
    }
    final d = visible.center - rect.center;
    _fitting = true;
    _transform.value = _transform.value.clone()
      ..translateByDouble(d.dx, d.dy, 0, 1);
    scrollMap(_transform, Offset.zero);
    _fitting = false;
    return true;
  }

  @override
  void didUpdateWidget(covariant MapEditor old) {
    super.didUpdateWidget(old);
    if (widget.reveal != old.reveal) {
      if (widget.reveal == null) _revealing = null;
      _askReveal();
    }
    if (widget.focused != old.focused ||
        !mapEquals(widget.usedIn, old.usedIn) ||
        (widget.onUsedIn == null) != (old.onUsedIn == null)) {
      _staticRevision++;
    }
    if (old.controller != widget.controller) {
      final prev = old.controller ?? _ownTransform;
      prev.removeListener(_zoomChanged);
      if (mapFit[prev] == _fitAgain) mapFit[prev] = null;
      mapFrame[_transform] = null;
      _transform.addListener(_zoomChanged);
      mapFit[_transform] = _fitAgain;
    }
    if (!listEquals(old.layers, widget.layers)) {
      _pendingLayers = null;
    }
    final savedChanged = !sameMapJson(old.saved, widget.saved);
    final graphChanged = !sameMapJson(old.graph, widget.graph);
    final smartChanged = old.smartCards != widget.smartCards;
    if (savedChanged || smartChanged) {
      if (savedChanged) _deferredOrder = null;
      _saved = widget.saved;
      _layout = null;
      if (!widget.smartCards) _openSmartColumn = null;
    }
    if (graphChanged &&
        _layout != null &&
        !_layout!.updateGraph(_shownGraph, fullGraph: widget.graph)) {
      if (_interaction &&
          (_saved['priority_columns'] as List? ?? const []).isNotEmpty) {
        _deferredOrder ??= _layout!.cards;
      }
      _layout = null;
    }
    if (savedChanged ||
        smartChanged ||
        old.staticState != widget.staticState ||
        !sameMapJson(mapAppearance(old.graph), mapAppearance(widget.graph)) ||
        old.controls != widget.controls ||
        old.tr != widget.tr ||
        (old.onOpen == null) != (widget.onOpen == null) ||
        (old.onSubagents == null) != (widget.onSubagents == null) ||
        !sameMapJson(_groups(old.groups), _groups(widget.groups))) {
      _staticRevision++;
    }
  }

  Object? _groups(List<MapGroup>? groups) => groups
      ?.map((g) => [g.category, g.label, g.count, g.found, g.available])
      .toList();

  @override
  void dispose() {
    _phase.dispose();
    _transform.removeListener(_zoomChanged);
    if (mapFit[_transform] == _fitAgain) mapFit[_transform] = null;
    _ownTransform.dispose();
    super.dispose();
  }

  void _renderChange(VoidCallback update) {
    setState(() {
      update();
      _staticRevision++;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _staticRevision++;
  }

  void _save(Map<String, dynamic> data) {
    _renderChange(() {
      _saved = data;
      _layout = null;
    });
    widget.onLayout?.call(data);
  }

  /// The width at the drag's start, then where the pointer has taken it.
  double _widthAtDrag = 0;

  void _dragColumn(int col, double dx) {
    _widthAtDrag = (_widthAtDrag + dx).clamp(
      mapColumnMinWidth,
      mapColumnMaxWidth,
    );
    _renderChange(() {
      _saved = {
        ..._saved,
        'column_widths': {
          ...(_saved['column_widths'] as Map? ?? const {}),
          mapColumnKeys[col]: _widthAtDrag.round(),
        },
      };
      _layout = null;
    });
  }

  void _resetColumn(int col) {
    _save({
      ..._saved,
      'column_widths': {...(_saved['column_widths'] as Map? ?? const {})}
        ..remove(mapColumnKeys[col]),
    });
  }

  void _cancel() {
    _renderChange(() {
      _pointerDrawing = false;
      _source = null;
      _moving = null;
      _cursor = null;
    });
  }

  /// Ctrl+Up and Ctrl+Down on a box or a card header: the keyboard's way to
  /// reorder, as the board's cards (the mouse drags).
  static Map<ShortcutActivator, VoidCallback> _reorderKeys(
    VoidCallback up,
    VoidCallback down,
  ) => {
    const SingleActivator(LogicalKeyboardKey.arrowUp, control: true): up,
    const SingleActivator(LogicalKeyboardKey.arrowDown, control: true): down,
  };

  void _setPriority(int column, bool enabled) {
    final keys = {
      ...(_saved['priority_columns'] as List? ?? const []).cast<String>(),
    };
    if (enabled) {
      keys.add(mapColumnKeys[column]);
    } else {
      keys.remove(mapColumnKeys[column]);
    }
    _deferredOrder = null;
    _save({..._saved, 'priority_columns': keys.toList()});
  }

  /// Keep the middle row at one line at every zoom. The preview only uses
  /// information already in the graph and never starts a server or tool.
  String _nodeSummary(MapLayout layout, Map<String, dynamic> node) {
    final id = node['id'] as String;
    final detail = node['detail'] as String? ?? '';
    if (node['status'] == 'missing' || node['kind'] == 'more') return detail;
    final peers = layout.connections[id] ?? const <String>{};
    final count = peers.isEmpty
        ? widget.tr('Not connected')
        : '${widget.tr('Connections')} · ${peers.length}';
    if (_detailLevel == 0) return count;
    final status = switch (node['kind']) {
      'mcp' => widget.tr(node['group'] == 'online' ? 'Online' : 'Local'),
      'model' when detail.isEmpty => widget.tr(
        id.startsWith('model:cloud:') ? 'Online' : 'Local',
      ),
      'cloud' => widget.tr('Online'),
      _ => detail,
    };
    if (_detailLevel == 2 && peers.isNotEmpty) {
      final names = peers
          .map((peer) => layout.nodes[peer]?['label'])
          .whereType<String>()
          .take(2)
          .join(', ');
      if (names.isNotEmpty) {
        return '${status.isEmpty ? count : status} · $names';
      }
    }
    if (status.isNotEmpty &&
        const {'mcp', 'skills', 'model', 'cloud'}.contains(node['kind'])) {
      return '$status · $count';
    }
    return status.isEmpty ? count : status;
  }

  bool _canReorder(MapLayout layout, int column) {
    if (!layout.priorityColumn(column)) return true;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(widget.tr('Switch to manual order to rearrange')),
          action: SnackBarAction(
            label: widget.tr('Manual order'),
            onPressed: () => _setPriority(column, false),
          ),
        ),
      );
    return false;
  }

  /// A box one place earlier or later among the boxes of its own card.
  void _moveBox(MapLayout layout, String id, int step) {
    if (!_canReorder(layout, layout.nodes[id]!['column'] as int)) return;
    final nodes = layout.cards[layout.cardOf[id]]!.nodes;
    final to = nodes.indexOf(id) + step;
    if (to < 0 || to >= nodes.length) return;
    _save(reorderMapBox(_saved, layout, id, to));
    _selectOnly(id);
  }

  /// After a box was moved: it alone is selected (what it was dropped over is
  /// not).
  void _selectOnly(String id) {
    _renderChange(() {
      _clickedLine = null;
      _hover = null;
      _selected
        ..clear()
        ..add(id);
    });
  }

  /// A card one place earlier or later in its own column.
  void _moveCard(MapLayout layout, MapCardLayout card, int step) {
    if (!_canReorder(layout, card.column)) return;
    final column = [
      for (final c in layout.cards.values)
        if (c.column == card.column) c.id,
    ];
    final to = column.indexOf(card.id) + step;
    if (to < 0 || to >= column.length) return;
    _save(reorderMapCard(_saved, layout, card.id, to));
  }

  /// Whether a box dragged to [cursor] is being moved inside its own card:
  /// the pointer is in that card (below its header) and the card has other
  /// boxes to place it among. Outside it the drag draws a connection.
  static bool _reorderingInCard(MapLayout layout, String id, Offset cursor) {
    final card = layout.cards[layout.cardOf[id]];
    if (card == null || card.nodes.length < 2) return false;
    final r = card.rect;
    return cursor.dx >= r.left &&
        cursor.dx <= r.right &&
        cursor.dy >= r.top + 36 &&
        cursor.dy <= r.bottom;
  }

  Offset _local(Offset global) =>
      (_board.currentContext!.findRenderObject() as RenderBox).globalToLocal(
        global,
      );
  void _begin(
    String source, {
    Map<String, dynamic>? edge,
    Offset? global,
    bool pointer = false,
  }) {
    _renderChange(() {
      // The hook being dragged stays; any other drawing ends the click.
      if (edge == null || _lineKey(edge) != _clickedLine) _clickedLine = null;
      _pointerDrawing = pointer;
      _source = source;
      _moving = edge;
      _cursor = global == null ? null : _local(global);
    });
  }

  void _drop(String? target) {
    final source = _source, moving = _moving;
    if (source == null) return;
    final layout = _layout;
    if (layout == null ||
        !layout.boxes.containsKey(source) ||
        (moving != null && !layout.boxes.containsKey(moving['target']))) {
      _cancel();
      return;
    }
    if (target != null && !layout.targetOk(source, target, moving: moving)) {
      final why = target == source || target == moving?['target']
          ? null
          : _whyNot(layout, source, target, moving);
      if (why != null) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(why)));
      }
      _cancel();
      return;
    }
    _cancel();
    if (target != null || moving != null) {
      widget.onEdit({'source': source, 'target': target, 'edge': ?moving});
    }
  }

  /// Why a drop was refused, in words a newcomer can act on.
  String _whyNot(
    MapLayout layout,
    String source,
    String target,
    Map<String, dynamic>? moving,
  ) {
    String label(String? id) => '${layout.nodes[id]?['label'] ?? id ?? ''}';
    String kind(String? id) => '${layout.nodes[id]?['kind'] ?? ''}';
    String fill(String key, List<String> args) {
      var text = widget.tr(key);
      for (final (i, a) in args.indexed) {
        text = text.replaceAll('{$i}', a);
      }
      return text;
    }

    // A box that is gone says so, whatever line was dropped on it.
    if (kind(target) == 'model' &&
        layout.nodes[target]?['status'] == 'missing') {
      return widget.tr('This model is no longer on this PC.');
    }
    final old = moving?['target'] as String?;
    if (old != null && kind(old) == 'model') {
      final provider = layout.providerFor(old);
      if (provider != null) {
        return fill('Only a model from {0} can replace this one.', [
          label(provider),
        ]);
      }
    }
    if (moving != null) {
      return widget.tr(
        'To change this connection, drop it on empty space, then draw the new one.',
      );
    }
    final model = kind(source) == 'model'
        ? source
        : kind(target) == 'model'
        ? target
        : null;
    final agent = kind(source) == 'agent'
        ? source
        : kind(target) == 'agent'
        ? target
        : null;
    if (model != null) {
      if (layout.nodes[model]?['status'] == 'missing') {
        return widget.tr('This model is no longer on this PC.');
      }
      final provider = layout.providerFor(model);
      if (agent != null &&
          provider != null &&
          !layout.connected(agent, provider)) {
        return fill('Connect {0} to {1} first, then choose this model.', [
          label(agent),
          label(provider),
        ]);
      }
      return widget.tr('This model cannot be connected here.');
    }
    final cloud = kind(source) == 'cloud'
        ? source
        : kind(target) == 'cloud'
        ? target
        : null;
    if (agent != null &&
        cloud != null &&
        layout.ownProvider(agent, cloud) &&
        !layout.ownLogin(agent)) {
      return widget.tr('This agent has no sign-in that the app can start.');
    }
    if (agent != null && cloud != null) {
      return fill(
        layout.connected(agent, cloud)
            ? 'To switch {0} to {1}, draw the line to one of its models.'
            : '{0} cannot use {1}.',
        [label(agent), label(cloud)],
      );
    }
    return widget.tr('These two boxes cannot be connected.');
  }

  void _choose(String id) {
    if (_source != null) {
      _drop(id);
      return;
    }
    final shift = HardwareKeyboard.instance.isShiftPressed;
    _renderChange(() {
      _clickedLine = null;
      // A second click on the only selected box ends the selection.
      if (!shift && _selected.length == 1 && _selected.contains(id)) {
        _selected.clear();
        return;
      }
      if (!shift) _selected.clear();
      if (widget.graph['nodes'] != null &&
          _layout!.nodes[id]?['kind'] == 'agent') {
        _selected.removeWhere((v) => _layout!.nodes[v]?['kind'] == 'agent');
      }
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  void _pin(String id) {
    final pins = {...(_saved['pins'] as List? ?? []).cast<String>()};
    if (!pins.add(id)) pins.remove(id);
    _save({..._saved, 'pins': pins.toList()});
  }

  /// The card's header symbol: all its boxes, or only what has a line or a pin.
  void _toggleUsedOnly(String id) {
    final used = {...(_saved['used_only'] as List? ?? []).cast<String>()};
    if (!used.remove(id)) used.add(id);
    _save({..._saved, 'used_only': used.toList()});
  }

  void _fold(String id) {
    final folded = {...(_saved['collapsed'] as List? ?? []).cast<String>()};
    if (!folded.add(id)) folded.remove(id);
    _save({..._saved, 'collapsed': folded.toList()});
  }

  void _panSmartCardIntoView(int col) {
    final layout = _layout ??= MapLayout(
      _shownGraph,
      _saved,
      smartCards: widget.smartCards,
      columns: _shownColumns,
      viewportWidth: _viewportWidth,
      fullGraph: widget.graph,
      deferredOrder: _deferredOrder,
    );
    final box = _viewport.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final visible = Rect.fromPoints(
      _transform.toScene(Offset.zero),
      _transform.toScene(Offset(box.size.width, box.size.height)),
    );
    final left = layout.columnX(col);
    final card = Rect.fromLTWH(left, 106, layout.columnWidthOf(col), 320);
    final dx = card.right > visible.right
        ? visible.right - 16 - card.right
        : card.left < visible.left
        ? visible.left + 16 - card.left
        : 0.0;
    final dy = card.bottom > visible.bottom
        ? visible.bottom - 16 - card.bottom
        : card.top < visible.top
        ? visible.top + 16 - card.top
        : 0.0;
    if (dx != 0 || dy != 0) {
      _transform.value = _transform.value.clone()
        ..translateByDouble(dx, dy, 0, 1);
    }
  }

  void _toggleSmartCard(int col) {
    setState(() {
      _pendingSmartMove = null;
      if (_openSmartColumn == col) {
        _openSmartColumn = null;
        return;
      }
      if (!_shownColumns.contains(col)) return;
      _openSmartColumn = col;
      _panSmartCardIntoView(col);
    });
  }

  Widget _columnChip(int col) {
    final layers = _pendingLayers ?? widget.layers!;
    final on = mapColumnLayers[col].any(layers.contains);
    return FilterChip(
      key: ValueKey('map-column-$col'),
      visualDensity: VisualDensity.compact,
      label: Text(widget.tr(mapColumnNames[col])),
      selected: on,
      onSelected: (value) => _toggleColumn(col, value),
    );
  }

  List<Map<String, dynamic>> _movable(String id, MapLayout layout) => [
    for (final e in layout.allEdges)
      if (layout.movable(e) && (e['source'] == id || e['target'] == id)) e,
  ];

  String _moveLabel(String id, Map<String, dynamic> edge, MapLayout layout) =>
      '${widget.tr('Move connection')}: ${_otherEnd(id, edge, layout)}';

  /// The box a line leads to from the box whose menu is open.
  String _otherEnd(String id, Map edge, MapLayout layout) =>
      '${layout.nodes[edge[edge['target'] == id ? 'source' : 'target']]?['label']}';

  Future<void> _chooseMove(String id, MapLayout layout) async {
    final edge = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(widget.tr('Move connection')),
        children: [
          for (final e in _movable(id, layout))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, e),
              child: Text(_otherEnd(id, e, layout)),
            ),
        ],
      ),
    );
    if (edge != null && mounted) _begin(edge['source'] as String, edge: edge);
  }

  Widget _node(
    String id,
    MapLayout layout,
    Set<String> lit, {
    required bool threeD,
    bool dimmed = false,
  }) {
    final node = layout.nodes[id]!, rect = layout.boxes[id]!;
    // While a box is moved inside its card no other box is a target (only
    // the separators show where it goes).
    final valid =
        _draggingBox == null &&
        _source != null &&
        layout.targetOk(_source!, id, moving: _moving);
    final colors = Theme.of(context).colorScheme;
    final radius = corners(context);
    final running = node['status'] == 'running';
    final missing = node['status'] == 'missing';
    final face = running
        ? colors.secondaryContainer
        : missing
        ? colors.surfaceContainerLowest
        : colors.surfaceContainer;
    // Center both icons at the original pin position, 13 px from the edge.
    // Extend their hit targets inward without moving either icon.
    const actionWidth = 40.0;
    const actionPadding = EdgeInsets.only(left: actionWidth - 2 * 13);
    final pins = (_saved['pins'] as List? ?? []);
    final command = id.startsWith('agent:') ? id.substring(6) : '';
    final activity = (widget.graph['activity'] as Map?)?[command] as Map?;
    final children = activity?['children'] as List? ?? [];
    final activeSubagents =
        (activity?['active_subagents'] as num?)?.toInt() ?? 0;
    final hasSubagents =
        node['kind'] == 'agent' &&
        widget.onSubagents != null &&
        activity?['subagents_supported'] == true &&
        children.isNotEmpty;
    final traffic = node['kind'] == 'agent'
        ? ((widget.graph['traffic'] as Map?)?[command] as Map?)
        : null;
    final hasTraffic = ((traffic?['connections'] as num?)?.toInt() ?? 0) > 0;

    return Positioned.fromRect(
      // Keyed by its id: when the order changes, the box keeps its state and
      // the keyboard (Ctrl+Up / Ctrl+Down) stays with it.
      key: ValueKey('map-node-$id'),
      rect: rect,
      child: MouseRegion(
        onEnter: (_) {
          if (_draggingBox == null) _renderChange(() => _hover = id);
        },
        onExit: (_) {
          if (_draggingBox == null) _renderChange(() => _hover = null);
        },
        child: GestureDetector(
          // Dragged inside its own card the box changes its place there
          // (separators show every place); dragged out of its card it draws a
          // connection as before (Uwe: as the plugin's map).
          onPanStart: (d) =>
              _begin(id, global: d.globalPosition, pointer: true),
          onPanUpdate: (d) => _renderChange(() {
            _cursor = _local(d.globalPosition);
            final reorder = _reorderingInCard(layout, id, _cursor!);
            if (reorder) _hover = null;
            _draggingBox = reorder ? id : null;
            _draggingBoxY = reorder ? _cursor!.dy : null;
          }),
          onPanEnd: (_) {
            final y = _draggingBox == id ? _draggingBoxY : null;
            if (y != null) {
              _renderChange(() {
                _draggingBox = null;
                _draggingBoxY = null;
              });
              _cancel();
              if (!_canReorder(layout, layout.nodes[id]!['column'] as int)) {
                return;
              }
              if (layout.boxDrop(id, y) case final drop?) {
                _save(reorderMapBox(_saved, layout, id, drop.$1));
              }
              _selectOnly(id);
              return;
            }
            _drop(_cursor == null ? null : layout.nodeAt(_cursor!));
          },
          onPanCancel: () {
            if (_draggingBox == id) {
              _renderChange(() {
                _draggingBox = null;
                _draggingBoxY = null;
              });
            }
            if (_pointerDrawing) _cancel();
          },
          // No tooltip on the card itself, only on its symbols (Uwe).
          child: Map3dBlock(
            enabled: threeD,
            radius: radius,
            inset: 4.0,
            faceColor: face,
            depth: map3dColumnDepth(node['column'] as int? ?? 1),
            accent: valid || lit.contains(id) || widget.focused == id
                ? colors.primary
                : running
                ? colors.secondary
                : missing
                ? colors.error
                : null,
            elevated:
                (_hover == id && _draggingBox == null) ||
                _selected.contains(id) ||
                valid ||
                running ||
                widget.focused == id,
            dimmed: dimmed,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Solid behind a faded box: a line passing under it stays hidden.
                Card(
                  key: ValueKey('box-backing-$id'),
                  color: colors.surfaceContainerLow,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(radius),
                  ),
                ),
                Opacity(
                  opacity: dimmed ? .68 : 1,
                  child: Card(
                    color: face,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(radius),
                      side: BorderSide(
                        color: valid || lit.contains(id) || widget.focused == id
                            ? colors.primary
                            : missing
                            ? colors.error
                            : colors.outlineVariant,
                        width:
                            valid ||
                                _selected.contains(id) ||
                                widget.focused == id
                            ? 3
                            : missing
                            ? 1.5
                            : 1,
                      ),
                    ),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CallbackShortcuts(
                            // Ctrl+Up / Ctrl+Down: the keyboard's way to reorder (the mouse drags the grip).
                            bindings: _reorderKeys(
                              () => _moveBox(layout, id, -1),
                              () => _moveBox(layout, id, 1),
                            ),
                            child: InkWell(
                              onTap: () => _choose(id),
                              onFocusChange: (focused) {
                                if (focused) {
                                  _focusedBoxes.add(id);
                                } else {
                                  _focusedBoxes.remove(id);
                                  if (mounted && _deferredOrder != null) {
                                    setState(() {});
                                  }
                                }
                              },
                              onSecondaryTap: () =>
                                  widget.onMenu?.call(context, node),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        GestureDetector(
                                          key: ValueKey('reorder-$id'),
                                          // Dragged by its grip: every place in
                                          // its card is shown, the one it goes
                                          // to strongest.
                                          onVerticalDragStart: (d) =>
                                              _renderChange(() {
                                                _hover = null;
                                                _draggingBox = id;
                                                _draggingBoxY = _local(
                                                  d.globalPosition,
                                                ).dy;
                                              }),
                                          onVerticalDragUpdate: (d) =>
                                              _renderChange(
                                                () => _draggingBoxY = _local(
                                                  d.globalPosition,
                                                ).dy,
                                              ),
                                          onVerticalDragEnd: (_) {
                                            final y = _draggingBoxY;
                                            _renderChange(() {
                                              _draggingBox = null;
                                              _draggingBoxY = null;
                                            });
                                            final drop =
                                                y == null ||
                                                    layout.boxes[id] == null
                                                ? null
                                                : layout.boxDrop(id, y);
                                            if (drop == null ||
                                                !_canReorder(
                                                  layout,
                                                  layout.nodes[id]!['column']
                                                      as int,
                                                )) {
                                              return;
                                            }
                                            _save(
                                              reorderMapBox(
                                                _saved,
                                                layout,
                                                id,
                                                drop.$1,
                                              ),
                                            );
                                            _selectOnly(id);
                                          },
                                          onVerticalDragCancel: () =>
                                              _renderChange(() {
                                                _draggingBox = null;
                                                _draggingBoxY = null;
                                              }),
                                          child: Tooltip(
                                            message: widget.tr('Reorder'),
                                            child: const MapIconHover(
                                              child: Icon(
                                                Icons.drag_handle,
                                                size: 16,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        // The name, the usage text centred
                                        // after it; the battery and the menu
                                        // stay at the right edge.
                                        Expanded(
                                          child: CardTitle(
                                            name: Text(
                                              widget.tr(
                                                node['label'] as String,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            usage: switch ((widget
                                                    .graph['usage_boxes']
                                                as Map?)?[id]) {
                                              final Map box => UsageBoxLabel(
                                                box: box,
                                                size:
                                                    (widget.graph['usage_box_size']
                                                                as int? ??
                                                            7)
                                                        .toDouble(),
                                              ),
                                              _ => null,
                                            },
                                          ),
                                        ),
                                        if (command.isNotEmpty &&
                                            widget.usedIn[command] != null &&
                                            widget.usedIn[command]! > 0)
                                          _UsedIn(
                                            count: widget.usedIn[command]!,
                                            tr: widget.tr,
                                            onTap: widget.onUsedIn == null
                                                ? null
                                                : () =>
                                                      widget.onUsedIn!(command),
                                          ),
                                        if ((widget.graph['update_badges']
                                                as Map?)?[id]
                                            case final List updates
                                            when updates.isNotEmpty)
                                          UpdateBadge(
                                            updates: updates,
                                            tr: widget.tr,
                                          ),
                                        if ((widget.graph['agent_badges']
                                                as Map?)?[id]
                                            case final Map badge)
                                          AgentBadge(badge: badge)
                                        else if (onlineAgent(node))
                                          NoBatteryHint(
                                            message: widget
                                                .tr(
                                                  '{0} reports no plan limits Maprisma can read, so there is no battery.',
                                                )
                                                .replaceAll(
                                                  '{0}',
                                                  widget.tr(
                                                    node['label'] as String,
                                                  ),
                                                ),
                                          ),
                                        PopupMenuButton<String>(
                                          padding: actionPadding,
                                          style:
                                              const ButtonStyle(
                                                fixedSize:
                                                    WidgetStatePropertyAll(
                                                      Size.fromWidth(
                                                        actionWidth,
                                                      ),
                                                    ),
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ).merge(
                                                _saved['hover_icons'] != false
                                                    ? mapIconButtonStyle
                                                    : null,
                                              ),
                                          tooltip: widget.tr('Actions'),
                                          onOpened: () => _menuOpen = true,
                                          onCanceled: () =>
                                              setState(() => _menuOpen = false),
                                          onSelected: (action) {
                                            setState(() => _menuOpen = false);
                                            switch (action) {
                                              case 'connect':
                                                _begin(id);
                                              case 'ask':
                                                widget.onAsk?.call(node);
                                              case 'projects':
                                                widget.onUsedIn?.call(command);
                                              case 'open':
                                                widget.onOpen?.call(node);
                                              case 'actions':
                                                widget.onMenu?.call(
                                                  context,
                                                  node,
                                                );
                                              case 'move':
                                                _chooseMove(id, layout);
                                              case 'forget':
                                                widget.onEdit({'forget': id});
                                              case 'disconnect_missing':
                                                final edge = _movable(
                                                  id,
                                                  layout,
                                                ).firstOrNull;
                                                if (edge != null) {
                                                  widget.onEdit({
                                                    'source':
                                                        edge['source']
                                                            as String,
                                                    'target': null,
                                                    'edge': edge,
                                                  });
                                                }
                                              case final update
                                                  when update.startsWith(
                                                    'update_',
                                                  ):
                                                widget.onUpdate?.call(
                                                  node,
                                                  update,
                                                );
                                              default:
                                                final edge = layout.allEdges
                                                    .firstWhere(
                                                      (e) =>
                                                          edgeKey(e) == action,
                                                    );
                                                _begin(
                                                  edge['source'] as String,
                                                  edge: edge,
                                                );
                                            }
                                          },
                                          itemBuilder: (_) => [
                                            // An update first (task 068).
                                            if (widget.onUpdate != null)
                                              for (final (action, label)
                                                  in updateMenuItems(
                                                    (widget.graph['update_badges']
                                                                as Map?)?[id]
                                                            as List? ??
                                                        const [],
                                                    widget.tr,
                                                  ))
                                                PopupMenuItem(
                                                  key: ValueKey('$action-$id'),
                                                  value: action,
                                                  child: Text(label),
                                                ),
                                            if (widget.onUsedIn != null &&
                                                command.isNotEmpty &&
                                                (widget.usedIn[command] ?? 0) >
                                                    0)
                                              PopupMenuItem(
                                                key: ValueKey('used-in-$id'),
                                                value: 'projects',
                                                child: Text(
                                                  usedInText(
                                                    widget.tr,
                                                    widget.usedIn[command]!,
                                                  ),
                                                ),
                                              ),
                                            if (!missing)
                                              PopupMenuItem(
                                                value: 'connect',
                                                child: Text(
                                                  widget.tr('Connect'),
                                                ),
                                              ),
                                            if (missing &&
                                                _movable(id, layout).isNotEmpty)
                                              PopupMenuItem(
                                                key: ValueKey('disconnect-$id'),
                                                value: 'disconnect_missing',
                                                child: Text(
                                                  widget.tr('Disconnect'),
                                                ),
                                              ),
                                            PopupMenuItem(
                                              value: 'open',
                                              child: Text(widget.tr('Details')),
                                            ),
                                            if (widget.onAsk != null &&
                                                const {
                                                  'agent',
                                                  'runtime',
                                                  'model',
                                                  'cloud',
                                                  'mcp',
                                                }.contains(node['kind']))
                                              PopupMenuItem(
                                                value: 'ask',
                                                child: Text(
                                                  widget.tr('Ask AI'),
                                                ),
                                              ),
                                            if (widget.onMenu != null)
                                              PopupMenuItem(
                                                value: 'actions',
                                                child: Text(
                                                  "${widget.tr('More')}…",
                                                ),
                                              ),
                                            // Many connections get a page of their own, or
                                            // the menu would fill the screen.
                                            if (node['kind'] == 'mcp' &&
                                                node['dim'] == true)
                                              PopupMenuItem(
                                                value: 'forget',
                                                child: Text(
                                                  widget.tr('Remove'),
                                                ),
                                              ),
                                            if (_movable(id, layout).length > 3)
                                              PopupMenuItem(
                                                value: 'move',
                                                child: Text(
                                                  '${widget.tr('Move connection')}…',
                                                ),
                                              )
                                            else
                                              for (final edge in _movable(
                                                id,
                                                layout,
                                              ))
                                                PopupMenuItem(
                                                  value: edgeKey(edge),
                                                  child: Text(
                                                    _moveLabel(
                                                      id,
                                                      edge,
                                                      layout,
                                                    ),
                                                  ),
                                                ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Text(
                                        _nodeSummary(layout, node),
                                        key: ValueKey('map-summary-$id'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: missing ? colors.error : null,
                                        ),
                                      ),
                                    ),
                                    if (hasSubagents ||
                                        hasTraffic ||
                                        widget.controls != null ||
                                        widget.onOpen != null)
                                      SizedBox(
                                        height: 26,
                                        child: Row(
                                          children: [
                                            if (hasSubagents)
                                              Tooltip(
                                                message:
                                                    '${widget.tr('Subagents')}: ${activity?['active_subagents']} / ${children.length}',
                                                child: InkWell(
                                                  key: ValueKey(
                                                    'subagents-$command',
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        cornerSizes(
                                                          context,
                                                        ).control,
                                                      ),
                                                  onTap: () =>
                                                      widget.onSubagents!(
                                                        command,
                                                      ),
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 4,
                                                          vertical: 2,
                                                        ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        MapIconHover(
                                                          child: Icon(
                                                            Icons
                                                                .account_tree_outlined,
                                                            size: 14,
                                                            color:
                                                                activeSubagents >
                                                                    0
                                                                ? mapCollaborationColor(
                                                                    colors,
                                                                  )
                                                                : colors
                                                                      .outline,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 4,
                                                        ),
                                                        Text(
                                                          '${children.length}',
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color:
                                                                activeSubagents >
                                                                    0
                                                                ? mapCollaborationColor(
                                                                    colors,
                                                                  )
                                                                : colors
                                                                      .outline,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            if (hasTraffic)
                                              IconButton(
                                                key: ValueKey(
                                                  'traffic-$command',
                                                ),
                                                padding: EdgeInsets.zero,
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 26,
                                                      minHeight: 24,
                                                    ),
                                                tooltip: trafficTooltip(
                                                  traffic!,
                                                  widget.tr,
                                                ),
                                                onPressed: () =>
                                                    showDialog<void>(
                                                      context: context,
                                                      builder: (_) =>
                                                          AgentTrafficDialog(
                                                            label: widget.tr(
                                                              node['label']
                                                                  as String,
                                                            ),
                                                            traffic: traffic,
                                                            tr: widget.tr,
                                                          ),
                                                    ),
                                                icon: const Icon(
                                                  Icons.swap_vert,
                                                  size: 16,
                                                ),
                                              ),
                                            if (widget.controls != null)
                                              Expanded(
                                                child: widget.controls!(node),
                                              )
                                            else if (widget.onOpen != null)
                                              IconButton(
                                                key: ValueKey('details-$id'),
                                                padding: EdgeInsets.zero,
                                                visualDensity:
                                                    VisualDensity.compact,
                                                constraints:
                                                    const BoxConstraints(
                                                      minWidth: 26,
                                                      minHeight: 24,
                                                    ),
                                                tooltip: widget.tr('Details'),
                                                onPressed: () =>
                                                    widget.onOpen!(node),
                                                icon: const Icon(
                                                  Icons.info_outline,
                                                  size: 16,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          width: actionWidth,
                          bottom: 4,
                          child: IconButton(
                            key: ValueKey('pin-$id'),
                            padding: actionPadding,
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(
                              minWidth: 26,
                              minHeight: 24,
                            ),
                            tooltip: widget.tr(
                              pins.contains(id) ? 'Unpin' : 'Pin',
                            ),
                            onPressed: () => _pin(id),
                            icon: Icon(
                              pins.contains(id)
                                  ? Icons.push_pin
                                  : Icons.push_pin_outlined,
                              size: 16,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => _buildEditor(context, constraints),
    );
  }

  Widget _buildEditor(BuildContext context, BoxConstraints constraints) {
    final threeD = map3dEnabled(_saved);
    final cards3d = map3dCardsEnabled(_saved);
    final groups3d = map3dGroupCardsEnabled(_saved);
    final usedOnly = {...(_saved['used_only'] as List? ?? []).cast<String>()};
    final vw = constraints.maxWidth.isFinite && constraints.maxWidth > 0
        ? constraints.maxWidth
        : MediaQuery.sizeOf(context).width;
    if ((vw - _viewportWidth).abs() > .5 ||
        (!_interaction && _deferredOrder != null)) {
      if (!_interaction) _deferredOrder = null;
      _viewportWidth = vw;
      _layout = null;
      _staticRevision++;
    }
    if (widget.smartStatusTarget case (
      final token,
      final targetCol,
    ) when token != _fitState.handledStatusToken) {
      _fitState.handledStatusToken = token;
      final index = mapSmartColumns.indexWhere((c) => c.$1 == targetCol);
      if (index >= 0) {
        _smartStatusTokens[targetCol] = token;
        if (!_columnsForSelection().contains(index)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _toggleColumn(index, true);
          });
        }
        _openSmartColumn = index;
        _pendingSmartPan = index;
      }
    }
    final shown = _columnsForSelection();
    if (!listEquals(shown, _shownColumns)) {
      _shownColumns = shown;
      _layout = null;
      _staticRevision++;
    }
    if (_pendingSmartMove case (
      final col,
      final targetCol,
      final request,
    ) when _shownColumns.contains(col)) {
      _pendingSmartMove = null;
      _smartPrompts[targetCol] = request;
      _openSmartColumn = col;
      _pendingSmartPan = col;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fit();
    });
    final layout = _layout ??= MapLayout(
      _shownGraph,
      _saved,
      smartCards: widget.smartCards,
      columns: _shownColumns,
      viewportWidth: _viewportWidth,
      fullGraph: widget.graph,
      deferredOrder: _deferredOrder,
    );
    if (_source != null &&
        (!layout.boxes.containsKey(_source) ||
            (_moving != null &&
                !layout.boxes.containsKey(_moving!['target'])))) {
      _pointerDrawing = false;
      _source = null;
      _moving = null;
      _cursor = null;
    }
    // Removed or filtered boxes may never receive focus-loss or pointer-exit.
    _focusedBoxes.removeWhere((id) => !layout.boxes.containsKey(id));
    if (_hover != null && !layout.boxes.containsKey(_hover)) _hover = null;
    if (_deferredOrder != null && !_interaction) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_interaction && _deferredOrder != null) {
          setState(() => _layout = null);
        }
      });
    }
    final colors = Theme.of(context).colorScheme;
    final working = <String, Rect>{
      if (widget.animate != 'off')
        for (final entry in (widget.graph['activity'] as Map? ?? {}).entries)
          if (entry.value['working'] == true)
            'agent:${entry.key}': ?layout.boxes['agent:${entry.key}'],
    };
    final active =
        widget.animate != 'off' &&
        layout.curves.any(
          (c) =>
              c.edge['active'] == true &&
              (widget.animate == 'all' || c.edge['activity'] == 'agent'),
        );
    // A second light layer only while a cooperation path is active.
    final collaborating = layout.curves.any(
      (c) => c.edge['collab'] == true && c.edge['active'] == true,
    );
    final motion =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    final flowing = active && motion;
    _phase.framesPerSecond = widget.lightFps;
    _phase.refreshRate = View.of(context).display.refreshRate;
    _phase.enabled = motion && (active || working.isNotEmpty);
    final seed = {..._selected, if (_draggingBox == null) ?_hover};
    final pinned = {...(_saved['pins'] as List? ?? []).cast<String>()};
    // A hidden column or a box a card leaves out has no lines to light.
    seed.retainWhere(layout.boxes.containsKey);
    pinned.retainWhere(layout.nodes.containsKey);
    // A selection lights its neighbours; a pin only itself and its lines.
    final lit = {...seed, ...pinned};
    for (final e in layout.allEdges) {
      // Not a connection: an offer, or a model merely in a provider's folder.
      // (A hidden agent → model line still lights the model: the chain.)
      if (e['kind'] == 'offer' ||
          e['kind'] == 'serves' && !layout.modelsInUse.contains(e['target'])) {
        continue;
      }
      if (seed.contains(e['source']) || seed.contains(e['target'])) {
        lit.addAll([e['source'] as String, e['target'] as String]);
      }
    }
    // A selection grays out what is not part of it; pins stay, as they do not
    // count as a selection and are lit themselves.
    final dimming = _selected.any(layout.boxes.containsKey);
    const toolbarHeight = 48.0;
    const toolbarGap = 8.0;
    final viewport = Size(
      vw,
      constraints.maxHeight - toolbarHeight - toolbarGap,
    );
    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape &&
            _source != null) {
          _cancel();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
        children: [
          SizedBox(
            height: toolbarHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_source != null) ...[
                              TextButton(
                                onPressed: _cancel,
                                child: Text(widget.tr('Cancel')),
                              ),
                              if (_moving != null)
                                TextButton(
                                  onPressed: () => _drop(null),
                                  child: Text(widget.tr('Disconnect')),
                                ),
                              const SizedBox(width: 6),
                            ],
                            if (widget.onLayers != null)
                              for (
                                var col = 0;
                                col < mapColumnLayers.length;
                                col++
                              ) ...[_columnChip(col), const SizedBox(width: 6)],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  MapZoomControl(controller: _transform, tr: widget.tr),
                ],
              ),
            ),
          ),
          const SizedBox(height: toolbarGap),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Listener(
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        GestureBinding.instance.pointerSignalResolver.register(
                          event,
                          (_) {
                            final delta = event.scrollDelta;
                            final keys = HardwareKeyboard.instance;
                            final zoom =
                                (_saved['wheel_zoom'] == true) !=
                                keys.isControlPressed;
                            if (delta.dy != 0 && zoom && !keys.isShiftPressed) {
                              zoomMapByWheel(_transform, delta.dy);
                            } else {
                              scrollMap(_transform, delta);
                            }
                          },
                        );
                      }
                    },
                    child: InteractiveViewer(
                      key: _viewport,
                      transformationController: _transform,
                      constrained: false,
                      scaleEnabled: false, // the listener owns wheel zoom
                      minScale: .3,
                      maxScale: 2,
                      boundaryMargin: const EdgeInsets.all(double.infinity),
                      child: SizedBox(
                        key: _board,
                        width: layout.size.width,
                        height: layout.size.height,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: MapStaticCache(
                                enabled: flowing,
                                viewport: viewport,
                                contentKey: _staticRevision,
                                controller: _transform,
                                child: MapCardLayer(
                                  hoverColor: _saved['hover_color'] as String?,
                                  highlightIcons:
                                      _saved['hover_icons'] != false,
                                  children: [
                                    Positioned.fill(
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTapUp: (d) {
                                          if (_source != null) {
                                            _drop(null);
                                            return;
                                          }
                                          final line = layout.lineAt(
                                            d.localPosition,
                                          );
                                          if (line != null &&
                                              line.edge['hints'] is List &&
                                              (line.edge['hints'] as List)
                                                  .isNotEmpty) {
                                            widget.onEdit({
                                              'failure': line.edge,
                                            });
                                          } else if ('${line?.edge['fixed'] ?? ''}'
                                              .isNotEmpty) {
                                            widget.onEdit({
                                              'fixed': line!.edge,
                                            });
                                          } else {
                                            _renderChange(() {
                                              _selected.clear();
                                              _clickedLine =
                                                  line != null &&
                                                      layout.movable(line.edge)
                                                  ? _lineKey(line.edge)
                                                  : null;
                                            });
                                          }
                                        },
                                        // The map's own surface (lines and
                                        // empty space) has a name of its own.
                                        child: Semantics(
                                          label: widget.tr('AI Map'),
                                          child: RepaintBoundary(
                                            child: CustomPaint(
                                              painter: _MapPaint(
                                                layout,
                                                colors,
                                                lit,
                                                _draggingBox == null
                                                    ? _source
                                                    : null,
                                                _draggingBox == null
                                                    ? _cursor
                                                    : null,
                                                _saved['card_border'] as Map?,
                                                dimming,
                                                pinned,
                                                corners(context),
                                                _saved['line_colors'] as Map? ??
                                                    const {},
                                                fadedLines:
                                                    _saved['dim_lines'] !=
                                                    false,
                                                threeD: threeD,
                                                groups3d: groups3d,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (widget.groups != null)
                                      for (
                                        var i = 0;
                                        i < widget.groups!.length;
                                        i++
                                      )
                                        if (_shownColumns.contains(i))
                                          Positioned(
                                            left: layout.columnX(i),
                                            top: 8,
                                            width: layout.columnWidthOf(i),
                                            height: 86,
                                            child: MapGroupCard(
                                              group: widget.groups![i],
                                              priority: layout.priorityColumn(
                                                i,
                                              ),
                                              onPriority: (enabled) =>
                                                  _setPriority(i, enabled),
                                              onAdd: widget.onAdd,
                                              tr: widget.tr,
                                              threeD: groups3d,
                                              onExpand: () =>
                                                  widget.onExpandGroup?.call(i),
                                            ),
                                          ),
                                    for (final card in layout.cards.values)
                                      Positioned(
                                        left: card.rect.left,
                                        top: card.rect.top,
                                        width: card.rect.width,
                                        height: 36,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onVerticalDragStart: (d) =>
                                              _renderChange(() {
                                                _draggingCard = card.id;
                                                _draggingCardY = _local(
                                                  d.globalPosition,
                                                ).dy;
                                              }),
                                          onVerticalDragUpdate: (d) =>
                                              _renderChange(
                                                () => _draggingCardY = _local(
                                                  d.globalPosition,
                                                ).dy,
                                              ),
                                          onVerticalDragEnd: (_) {
                                            final y = _draggingCardY;
                                            _draggingCard = null;
                                            _draggingCardY = null;
                                            if (y == null ||
                                                !_canReorder(
                                                  layout,
                                                  card.column,
                                                )) {
                                              _renderChange(() {});
                                              return;
                                            }
                                            _save(
                                              reorderMapCard(
                                                _saved,
                                                layout,
                                                card.id,
                                                layout.cardDrop(card.id, y).$1,
                                              ),
                                            );
                                          },
                                          onVerticalDragCancel: () =>
                                              _renderChange(() {
                                                _draggingCard = null;
                                                _draggingCardY = null;
                                              }),
                                          child: CallbackShortcuts(
                                            bindings: _reorderKeys(
                                              () => _moveCard(layout, card, -1),
                                              () => _moveCard(layout, card, 1),
                                            ),
                                            child: Row(
                                              children: [
                                                IconButton(
                                                  tooltip: widget.tr(
                                                    card.folded
                                                        ? 'Expand'
                                                        : 'Collapse',
                                                  ),
                                                  onPressed: () =>
                                                      _fold(card.id),
                                                  icon: Icon(
                                                    card.folded
                                                        ? Icons.chevron_right
                                                        : Icons.expand_more,
                                                    size: 18,
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Text(
                                                    widget.tr(card.label),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                if (card.all.isNotEmpty)
                                                  IconButton(
                                                    key: ValueKey(
                                                      'card-used-only-${card.id}',
                                                    ),
                                                    tooltip: widget.tr(
                                                      usedOnly.contains(card.id)
                                                          ? 'Show all'
                                                          : 'Show only what is connected or pinned',
                                                    ),
                                                    onPressed: () =>
                                                        _toggleUsedOnly(
                                                          card.id,
                                                        ),
                                                    icon: Icon(
                                                      usedOnly.contains(card.id)
                                                          ? Icons.filter_alt
                                                          : Icons
                                                                .filter_alt_off_outlined,
                                                      size: 18,
                                                    ),
                                                  ),
                                                // The header is dragged to move
                                                // the card; the grip only shows
                                                // it (no menu).
                                                MouseRegion(
                                                  key: ValueKey(
                                                    'card-grip-${card.id}',
                                                  ),
                                                  cursor:
                                                      SystemMouseCursors.grab,
                                                  child: Tooltip(
                                                    message: widget.tr(
                                                      'Move card',
                                                    ),
                                                    child: const MapIconHover(
                                                      child: Padding(
                                                        padding: EdgeInsets.all(
                                                          8,
                                                        ),
                                                        child: Icon(
                                                          Icons.drag_indicator,
                                                          size: 18,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (widget.onAdd != null)
                                      for (final card in layout.cards.values)
                                        for (
                                          var i = 0;
                                          i < card.adds.length;
                                          i++
                                        )
                                          Positioned.fromRect(
                                            rect: card.adds[i].$1,
                                            child: MapAddCard(
                                              key: ValueKey(
                                                card.adds.length == 1
                                                    ? 'card-add-${card.id}'
                                                    : 'card-add-${card.id}-${card.adds[i].$3}',
                                              ),
                                              label: widget.tr(
                                                switch (card.adds[i].$2) {
                                                  'mcp' => 'Add MCP server',
                                                  'skills' => 'Add skills',
                                                  _ => 'Add model',
                                                },
                                              ),
                                              hint: switch (card.adds[i].$2) {
                                                'mcp' => widget.tr(
                                                  'Recommended, registry, this PC',
                                                ),
                                                'skills' => widget.tr(
                                                  'This PC or the web',
                                                ),
                                                _ =>
                                                  widget
                                                      .tr('Download for {0}')
                                                      .replaceAll(
                                                        '{0}',
                                                        '${layout.nodes['runtime:${card.adds[i].$3}']?['label'] ?? card.adds[i].$3}',
                                                      ),
                                              },
                                              onTap: () => widget.onAdd!(
                                                card.adds[i].$2,
                                                card.adds[i].$3,
                                              ),
                                            ),
                                          ),
                                    if (widget.onMissing != null)
                                      for (final card in layout.cards.values)
                                        for (final (rect, item) in card.missing)
                                          Positioned.fromRect(
                                            rect: rect,
                                            child: MapMissingCard(
                                              key: ValueKey(
                                                'card-missing-${item['command']}',
                                              ),
                                              name: '${item['name']}',
                                              tr: widget.tr,
                                              onAction: (context, action) =>
                                                  widget.onMissing!(
                                                    context,
                                                    action,
                                                    item,
                                                  ),
                                            ),
                                          ),
                                    // While a card is dragged: a faint line
                                    // in every gap of its column it can go
                                    // to, under the strong one where it goes.
                                    if (_draggingCard != null &&
                                        layout.cards.containsKey(_draggingCard))
                                      for (final (i, gap)
                                          in layout
                                              .cardGaps(_draggingCard!)
                                              .indexed)
                                        Positioned.fromRect(
                                          rect: gap,
                                          child: IgnorePointer(
                                            child: ColoredBox(
                                              key: ValueKey('card-gap-$i'),
                                              color: colors.primary.withValues(
                                                alpha: 0.35,
                                              ),
                                            ),
                                          ),
                                        ),
                                    if (_draggingCard != null &&
                                        _draggingCardY != null &&
                                        layout.cards.containsKey(_draggingCard))
                                      Positioned.fromRect(
                                        rect: layout
                                            .cardDrop(
                                              _draggingCard!,
                                              _draggingCardY!,
                                            )
                                            .$2,
                                        child: IgnorePointer(
                                          child: ColoredBox(
                                            key: const ValueKey(
                                              'card-drop-line',
                                            ),
                                            color: colors.primary,
                                          ),
                                        ),
                                      ),
                                    for (final id in layout.boxes.keys)
                                      _node(
                                        id,
                                        layout,
                                        lit,
                                        threeD: cards3d,
                                        dimmed:
                                            !lit.contains(id) &&
                                            (dimming ||
                                                layout.nodes[id]?['dim'] ==
                                                    true ||
                                                layout.nodes[id]?['status'] ==
                                                    'missing'),
                                      ),
                                    // While a box is dragged by its grip: a
                                    // faint line at every place in its card,
                                    // a strong one where it goes now.
                                    if (_draggingBox != null &&
                                        layout.boxes.containsKey(_draggingBox))
                                      for (final (i, gap)
                                          in layout
                                              .boxGaps(_draggingBox!)
                                              .indexed)
                                        Positioned.fromRect(
                                          rect: gap,
                                          child: IgnorePointer(
                                            child: ColoredBox(
                                              key: ValueKey('box-gap-$i'),
                                              color: colors.primary.withValues(
                                                alpha: 0.35,
                                              ),
                                            ),
                                          ),
                                        ),
                                    if (_draggingBox != null &&
                                        _draggingBoxY != null &&
                                        layout.boxes.containsKey(_draggingBox))
                                      if (layout.boxDrop(
                                            _draggingBox!,
                                            _draggingBoxY!,
                                          )
                                          case final drop?)
                                        Positioned.fromRect(
                                          rect: Rect.fromLTWH(
                                            drop.$2.left,
                                            drop.$2.top - 0.5,
                                            drop.$2.width,
                                            3,
                                          ),
                                          child: IgnorePointer(
                                            child: ColoredBox(
                                              key: const ValueKey(
                                                'box-drop-line',
                                              ),
                                              color: colors.primary,
                                            ),
                                          ),
                                        ),
                                  ],
                                ),
                              ),
                            ),
                            for (final entry in working.entries)
                              Positioned(
                                key: ValueKey('working-${entry.key}'),
                                left: entry.value.right - 18,
                                top: entry.value.center.dy - 10,
                                width: 20,
                                height: 20,
                                child: IgnorePointer(
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: AgentPulsePainter(
                                        motion ? _phase : null,
                                        colors.primary,
                                        colors.surface,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (flowing)
                              Positioned.fill(
                                child: MapLightLayer(
                                  layout: layout,
                                  clock: _phase,
                                  color: colors.primary,
                                  mode: widget.animate,
                                  style: widget.lightStyle,
                                  threeD: threeD,
                                  // Only split while agents work together.
                                  collaboration: collaborating ? false : null,
                                ),
                              ),
                            if (flowing && collaborating)
                              Positioned.fill(
                                child: MapLightLayer(
                                  layout: layout,
                                  clock: _phase,
                                  color: mapCollaborationColor(colors),
                                  mode: widget.animate,
                                  style: widget.lightStyle,
                                  threeD: threeD,
                                  collaboration: true,
                                ),
                              ),
                            for (final col in _shownColumns)
                              for (final left in [true, false])
                                Positioned(
                                  left:
                                      layout.columnX(col) +
                                      (left ? 0 : layout.columnWidthOf(col)) -
                                      5,
                                  top: 8,
                                  bottom: 0,
                                  width: 10,
                                  child: _ColumnEdge(
                                    key: ValueKey(
                                      'column-edge-${mapColumnKeys[col]}-${left ? 'left' : 'right'}',
                                    ),
                                    tooltip: widget.tr(_columnHint),
                                    onStart: () => _widthAtDrag = layout
                                        .columnWidthOf(col),
                                    onDrag: (dx) =>
                                        _dragColumn(col, left ? -dx : dx),
                                    onEnd: () => widget.onLayout?.call(_saved),
                                    onReset: () => _resetColumn(col),
                                  ),
                                ),
                            for (final curve in layout.curves.where(
                              (c) =>
                                  layout.movable(c.edge) &&
                                  (_selected.contains(c.edge['source']) ||
                                      _selected.contains(c.edge['target']) ||
                                      _clickedLine == _lineKey(c.edge)),
                            ))
                              Positioned(
                                left: layout.hookOf(curve).dx - 12,
                                top: layout.hookOf(curve).dy - 12,
                                width: 24,
                                height: 24,
                                child: GestureDetector(
                                  onPanStart: (d) => _begin(
                                    curve.edge['source'] as String,
                                    edge: curve.edge,
                                    global: d.globalPosition,
                                    pointer: true,
                                  ),
                                  onPanUpdate: (d) => _renderChange(
                                    () => _cursor = _local(d.globalPosition),
                                  ),
                                  onPanEnd: (_) => _drop(
                                    _cursor == null
                                        ? null
                                        : layout.nodeAt(_cursor!),
                                  ),
                                  onPanCancel: () {
                                    if (_pointerDrawing) _cancel();
                                  },
                                  child: IconButton(
                                    padding: EdgeInsets.zero,
                                    tooltip: widget.tr(
                                      'Move this connection to another compatible box, or to empty space to disconnect.',
                                    ),
                                    onPressed: () => _begin(
                                      curve.edge['source'] as String,
                                      edge: curve.edge,
                                    ),
                                    icon: const Icon(
                                      Icons.circle,
                                      color: Colors.orange,
                                      size: 13,
                                    ),
                                  ),
                                ),
                              ),
                            if (widget.smartCards)
                              for (final col in [
                                for (var i = 0; i < mapSmartColumns.length; i++)
                                  if (i != _openSmartColumn) i,
                                ?_openSmartColumn,
                              ])
                                Positioned(
                                  key: ValueKey(
                                    'smart-card-slot-${mapSmartColumns[col].$1}',
                                  ),
                                  left: layout.columnX(col),
                                  top: 106,
                                  width: layout.columnWidthOf(col),
                                  child: Visibility(
                                    visible: _shownColumns.contains(col),
                                    maintainState: true,
                                    child: MapSmartCard(
                                      key: ValueKey(
                                        'smart-card-${mapSmartColumns[col].$1}',
                                      ),
                                      width: layout.columnWidthOf(col),
                                      column: mapSmartColumns[col].$1,
                                      onProvider: widget.onSmartProvider,
                                      onTask: widget.onSmartTask,
                                      takesRequests:
                                          widget.smartAskColumns?.contains(
                                            mapSmartColumns[col].$1,
                                          ) ??
                                          true,
                                      title: mapSmartColumns[col].$2,
                                      open: _openSmartColumn == col,
                                      enabled:
                                          widget.layers == null ||
                                          mapColumnLayers[col].any(
                                            widget.layers!.contains,
                                          ),
                                      onToggle: () => _toggleSmartCard(col),
                                      tr: widget.tr,
                                      helpers: widget.smartHelpers,
                                      client: widget.client,
                                      initialPrompt:
                                          _smartPrompts[mapSmartColumns[col]
                                              .$1],
                                      onMoveToColumn: (targetCol, request) {
                                        final index = mapSmartColumns
                                            .indexWhere(
                                              (c) => c.$1 == targetCol,
                                            );
                                        if (index < 0) return;
                                        if (!_shownColumns.contains(index)) {
                                          _pendingSmartMove = (
                                            index,
                                            targetCol,
                                            request,
                                          );
                                          _toggleColumn(index, true);
                                          return;
                                        }
                                        _smartPrompts[targetCol] = request;
                                        _toggleSmartCard(index);
                                      },
                                      onApplied: widget.onSmartApplied,
                                      status: widget.smartStatus,
                                      statusTrigger:
                                          _smartStatusTokens[mapSmartColumns[col]
                                              .$1] ??
                                          0,
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String trafficSizeText(num bytes) {
  final b = bytes < 0 ? 0 : bytes;
  if (b < 1024) return '${b.round()} B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  if (b < 1024 * 1024 * 1024) {
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String trafficRateText(num bytesPerSecond) =>
    '${trafficSizeText(bytesPerSecond)}/s';

String trafficTooltip(Map traffic, String Function(String) tr) =>
    tr('Network: ↓ {0} ↑ {1}. Click for its network statistics.')
        .replaceAll('{0}', trafficRateText(traffic['rate_in'] as num? ?? 0))
        .replaceAll('{1}', trafficRateText(traffic['rate_out'] as num? ?? 0));

class AgentTrafficDialog extends StatelessWidget {
  const AgentTrafficDialog({
    super.key,
    required this.label,
    required this.traffic,
    required this.tr,
  });

  final String label;
  final Map traffic;
  final String Function(String) tr;

  @override
  Widget build(BuildContext context) {
    final since = '${traffic['since'] ?? ''}'.trim();
    final received = traffic['received'] as num? ?? 0;
    final sent = traffic['sent'] as num? ?? 0;
    final connections = (traffic['connections'] as num? ?? 0).toInt();
    final rateIn = traffic['rate_in'] as num? ?? 0;
    final rateOut = traffic['rate_out'] as num? ?? 0;
    final places = (traffic['places'] as List? ?? const []).cast<Map>();
    final programs = (traffic['programs'] as List? ?? const []).cast<Map>();
    String placeKind(String? kind) => switch (kind) {
      'api' => tr('Online API'),
      'local' || 'local-llm' => tr('This PC'),
      'lan' => tr('Local network'),
      _ => tr('Internet'),
    };
    return AlertDialog(
      title: Text(tr('Network · {0}').replaceAll('{0}', label)),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (since.isNotEmpty) ...[
                Text(
                  '${tr('Counted since')}: $since',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
              ],
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  Text(
                    '${tr('In')}: ${trafficSizeText(received)} (${trafficRateText(rateIn)})',
                  ),
                  Text(
                    '${tr('Out')}: ${trafficSizeText(sent)} (${trafficRateText(rateOut)})',
                  ),
                  Text('${tr('Connections')}: $connections'),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                tr('Where it goes'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              if (places.isEmpty)
                Text(tr('No connections yet.'))
              else
                for (final place in places)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '${place['name']} · ${placeKind(place['kind'] as String?)} · ↓ ${trafficSizeText(place['received'] as num? ?? 0)} ↑ ${trafficSizeText(place['sent'] as num? ?? 0)} (${place['connections']})',
                    ),
                  ),
              const SizedBox(height: 12),
              Text(
                tr('Programs'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              if (programs.isEmpty)
                Text(tr('No program has moved data yet.'))
              else
                for (final prog in programs)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '${prog['name']} · ↓ ${trafficSizeText(prog['received'] as num? ?? 0)} ↑ ${trafficSizeText(prog['sent'] as num? ?? 0)}',
                    ),
                  ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Close')),
        ),
      ],
    );
  }
}

class _MapPaint extends CustomPainter {
  _MapPaint(
    this.layout,
    this.colors,
    this.lit,
    this.source,
    this.cursor,
    this.border,
    this.dimming,
    this.pinned,
    this.radius,
    this.lineColors, {
    this.fadedLines = true,
    required this.threeD,
    required this.groups3d,
  });
  final MapLayout layout;

  /// The corners of Settings › Corners.
  final double radius;

  /// Settings › Map: a colour per kind of line.
  final Map lineColors;
  final ColorScheme colors;
  final Set<String> lit;
  final String? source;
  final Offset? cursor;

  /// Settings › Map: on, width, color; no color is the theme's.
  final Map? border;

  /// Something is selected: lines not part of it fade.
  final bool dimming;

  /// Settings › Map › Show faded lines: off, lines not part of the
  /// selection are not drawn at all.
  final bool fadedLines;

  /// The stage and cables keep their styling when group cards are flat.
  final bool threeD;
  final bool groups3d;
  final Set<String> pinned;
  @override
  void paint(Canvas canvas, Size size) {
    if (threeD) {
      paintMap3dStage(canvas, size, colors);
    }
    final paint = Paint();
    final edge = border?['on'] == true
        ? (Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = (border!['width'] as int? ?? 1).toDouble()
            ..color =
                mapColor(border!['color'] as String?, colors) ?? colors.outline)
        : null;
    final inside = Path();
    for (final card in layout.cards.values) {
      final shape = RRect.fromRectAndRadius(card.rect, Radius.circular(radius));
      inside.addRRect(shape);
      if (groups3d) {
        paintMap3dCard(
          canvas,
          card.rect,
          radius: radius,
          colors: colors,
          folded: card.folded,
          borderPaint: edge,
        );
      } else {
        paint
          ..style = PaintingStyle.fill
          ..color = colors.surfaceContainerLow;
        canvas.drawRRect(shape, paint);
        if (edge != null) canvas.drawRRect(shape, edge);
      }
    }
    // With a border drawn, a line does not cross a card: it shows between them.
    canvas.save();
    if (edge != null) {
      canvas.clipPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRect(Offset.zero & size),
          inside,
        ),
      );
    }
    void line(MapCurve curve) {
      final edge = curve.edge,
          related =
              lit.isEmpty ||
              lit.contains(edge['source']) && lit.contains(edge['target']) ||
              pinned.contains(edge['source']) ||
              pinned.contains(edge['target']);
      if (dimming && !related && !fadedLines) return;
      final error =
          edge['failed'] == 'error' ||
          (edge['kind'] == 'serves' &&
              layout.nodes[edge['target']]?['status'] == 'missing') ||
          (edge['hints'] as List? ?? const []).any(
            (hint) => hint is Map && hint['level'] == 'error',
          );
      final kind = mapLineKind('${edge['kind']}');
      final own = kind == null
          ? null
          : mapColor(lineColors[kind] as String?, colors);
      // Working together now: strong; an agent link after the work: calm.
      final working = edge['collab'] == true && edge['active'] == true;
      final link = edge['kind'] == agentLink;
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = working
            ? 2.8
            : related
            ? 2
            : 1
        ..color = error
            ? colors.error
            : working
            ? mapCollaborationColor(colors)
            : link
            ? mapCollaborationColor(colors).withValues(alpha: .45)
            : related
            ? own ?? colors.primary
            : own?.withValues(alpha: .45) ?? colors.outlineVariant;
      if (dimming && !related) paint.color = paint.color.withValues(alpha: .2);
      if (threeD) {
        paintMap3dCable(
          canvas,
          curve.path,
          start: curve.start,
          end: curve.end,
          color: paint.color,
          width: paint.strokeWidth,
          colors: colors,
          castShadow: !(dimming && !related),
          sockets: !(dimming && !related) && !link,
        );
      } else {
        canvas.drawPath(curve.path, paint);
      }
      // Who hands work to whom: an arrow into the agent that is used.
      if (link) {
        final tip = curve.end, back = curve.point(.9);
        final dir = tip - back;
        final unit = dir.distance == 0
            ? const Offset(-1, 0)
            : dir / dir.distance;
        final normal = Offset(-unit.dy, unit.dx);
        canvas.drawPath(
          Path()
            ..moveTo(tip.dx, tip.dy)
            ..lineTo(
              tip.dx - unit.dx * 8 + normal.dx * 4,
              tip.dy - unit.dy * 8 + normal.dy * 4,
            )
            ..lineTo(
              tip.dx - unit.dx * 8 - normal.dx * 4,
              tip.dy - unit.dy * 8 - normal.dy * 4,
            )
            ..close(),
          Paint()
            ..style = PaintingStyle.fill
            ..color = paint.color,
        );
      }
    }

    for (final curve in layout.curves) {
      if (curve.edge['kind'] != agentLink) line(curve);
    }
    canvas.restore();
    // Two agents in one card: their bend stays whole.
    for (final curve in layout.curves) {
      if (curve.edge['kind'] == agentLink) line(curve);
    }
    if (source != null && cursor != null && layout.boxes[source] != null) {
      final rect = layout.boxes[source]!;
      final curve = MapCurve(const {}, rect.center, cursor!);
      if (threeD) {
        paintMap3dCable(
          canvas,
          curve.path,
          start: rect.center,
          end: cursor!,
          color: colors.primary,
          width: 2.2,
          colors: colors,
          castShadow: true,
        );
      } else {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = colors.primary;
        canvas.drawPath(curve.path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MapPaint old) => true;
}

const _columnHint =
    'Drag a border to change the width; a double click restores the default.';

/// The left or right border of a column.
class _ColumnEdge extends StatelessWidget {
  const _ColumnEdge({
    super.key,
    required this.tooltip,
    required this.onStart,
    required this.onDrag,
    required this.onEnd,
    required this.onReset,
  });

  final String tooltip;
  final VoidCallback onStart, onEnd, onReset;
  final ValueChanged<double> onDrag;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    waitDuration: const Duration(seconds: 1),
    child: MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => onStart(),
        onHorizontalDragUpdate: (d) => onDrag(d.delta.dx),
        onHorizontalDragEnd: (_) => onEnd(),
        onDoubleTap: onReset,
      ),
    ),
  );
}

/// "Used in 1 project" / "Used in N projects".
String usedInText(String Function(String) tr, int count) => count == 1
    ? tr('Used in 1 project')
    : tr('Used in {0} projects').replaceAll('{0}', '$count');

/// The agent box's "Used in N projects" badge (task 091): opens Projects
/// with the agent chip.
class _UsedIn extends StatelessWidget {
  const _UsedIn({required this.count, required this.tr, this.onTap});
  final int count;
  final String Function(String) tr;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = usedInText(tr, count);
    // The InkWell keeps its tap, focus and enabled state for screen
    // readers; they read the sentence, not the bare number.
    return Tooltip(
      message: text,
      excludeFromSemantics: true,
      child: InkWell(
        key: const ValueKey('used-in-badge'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Semantics(
          button: true,
          label: text,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const MapIconHover(
                    child: Icon(Icons.folder_copy_outlined, size: 14),
                  ),
                  const SizedBox(width: 4),
                  Text('$count', style: const TextStyle(fontSize: 11)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
