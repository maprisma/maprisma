import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' show ColorScheme;
import 'package:flutter/painting.dart';

import 'map_snapshot.dart';

/// The saved layout's names for the four columns, in order.
const mapColumnKeys = ['mcp', 'agents', 'providers', 'models'];
const mapColumnMinWidth = 200.0, mapColumnMaxWidth = 900.0;

/// The theme's colours a user can choose, as saved: `theme:<name>`.
const mapThemeColors = ['primary', 'secondary', 'tertiary', 'outline'];

/// A saved `#rrggbb` or `theme:<name>`; null for none or a broken one.
Color? mapColor(String? value, ColorScheme colors) {
  if (value != null && value.startsWith('theme:')) {
    return switch (value.substring(6)) {
      'primary' => colors.primary,
      'secondary' => colors.secondary,
      'tertiary' => colors.tertiary,
      'outline' => colors.outline,
      _ => null,
    };
  }
  final number = int.tryParse(value?.replaceFirst('#', '') ?? '', radix: 16);
  return number == null ? null : Color(0xFF000000 | number);
}

/// Keep collaboration paths distinct from the theme's normal active paths.
/// The hue stays well away from the error colour, which is reserved for broken
/// connections: with a blue primary a fixed offset would land on red.
Color mapCollaborationColor(ColorScheme colors) {
  final primary = HSLColor.fromColor(colors.primary);
  final error = HSLColor.fromColor(colors.error).hue;
  double apart(double a, double b) {
    final d = (a - b).abs() % 360;
    return math.min(d, 360 - d);
  }

  var hue = (primary.hue + 145) % 360;
  for (final offset in const [145.0, 180.0, -145.0, 110.0, -110.0]) {
    final candidate = (primary.hue + offset) % 360;
    if (apart(candidate, error) >= 45) {
      hue = candidate;
      break;
    }
  }
  return primary
      .withHue(hue)
      .withSaturation(math.max(primary.saturation, .65))
      .toColor();
}

/// Which line a colour of Settings › Map is for.
String? mapLineKind(String kind) => switch (kind) {
  'uses' || 'available' => 'provider',
  'default' || 'live' => 'model',
  'serves' => 'serves',
  'mcp' => 'mcp',
  'skills' => 'skills',
  _ => null,
};

const mapBoxWidth = 242.0, mapBoxHeight = 128.0, mapRowStep = 146.0;
String edgeKey(Map<String, dynamic> e) =>
    '${e['source']}|${e['target']}|${e['kind']}';

/// subagents.agents_using_agents on the map: an agent that started another
/// one and uses it (activity.uses), an arrow from the first to the second,
/// lit while either works. Drawn only, never edited.
const agentLink = 'agent-link';

Map<String, dynamic> withAgentLinks(Map<String, dynamic> graph) {
  final activity = (graph['activity'] as Map?) ?? const {};
  final nodes = {
    for (final n in (graph['nodes'] as List? ?? const []).cast<Map>()) n['id'],
  };
  final called = <String>{};
  void visit(String command, Set<String> path) {
    if (!path.add(command)) return;
    for (final used
        in ((activity[command] as Map?)?['uses'] as List? ?? const [])) {
      if (nodes.contains('agent:$used')) {
        called.add('$used');
        visit('$used', path);
      }
    }
    path.remove(command);
  }

  for (final command in activity.keys) {
    visit('$command', <String>{});
  }
  final links = <Map<String, dynamic>>[
    for (final e in activity.entries)
      for (final used in ((e.value as Map?)?['uses'] as List? ?? const []))
        if (nodes.contains('agent:${e.key}') && nodes.contains('agent:$used'))
          {
            'source': 'agent:${e.key}',
            'target': 'agent:$used',
            'kind': agentLink,
            'collab': true,
            'activity': 'agent',
            'active':
                (e.value as Map)['working'] == true ||
                (activity[used] as Map?)?['working'] == true,
          },
  ];
  if (links.isEmpty) return graph;
  final calledModels = {
    for (final e in graph['edges'] as List? ?? const [])
      if (e is Map &&
          e['kind'] == 'default' &&
          e['active'] == true &&
          '${e['source']}'.startsWith('agent:') &&
          called.contains('${e['source']}'.substring(6)))
        e['target'],
  };
  return {
    ...graph,
    'edges': [
      for (final e in graph['edges'] as List? ?? const [])
        if (e is Map &&
            e['active'] == true &&
            ('${e['source']}'.startsWith('agent:') &&
                    called.contains('${e['source']}'.substring(6)) ||
                // The called agent's model is drawn from its provider: that
                // step of the chain takes the collaboration colour too.
                e['kind'] == 'serves' && calledModels.contains(e['target'])))
          // Typed: the layout casts every edge to Map<String, dynamic>; an
          // untyped literal here blanked the whole map (0.13.0).
          <String, dynamic>{...e, 'collab': true}
        else
          e,
      ...links,
    ],
  };
}

/// The height an add card takes at the end of a card (with its gap).
const mapAddStep = 52.0, mapAddHeight = 40.0;

class MapCardLayout {
  MapCardLayout(
    this.id,
    this.column,
    this.label,
    this.rect,
    this.nodes,
    this.folded, {
    List<String>? all,
    this.add,
    this.addKind = '',
    this.addTarget = '',
    List<(Rect, String, String)>? adds,
    this.missing = const [],
  }) : all = all ?? nodes,
       adds = adds ?? [if (add != null) (add, addKind, addTarget)];
  final String id, label;

  /// The add card last in the card (Add MCP server, Add skills, Add model),
  /// null for cards without one or folded ones.
  final Rect? add;

  /// What it adds ('mcp', 'skills', 'model') and, for a model, the local
  /// LLM that serves this folder (its runtime key).
  final String addKind, addTarget;

  /// All add cards inside this card (one for MCP/skills, or one per local LLM
  /// in a shared or empty local models card).
  final List<(Rect, String, String)> adds;

  /// Programs to install (agent or local LLM add-on on, program not on this
  /// PC), each a dashed card with its place: at the end of the online agents
  /// card or the local providers card, not when it is folded.
  final List<(Rect, Map<String, dynamic>)> missing;

  /// Every box of the card, also those a used-only card leaves out.
  final List<String> all;
  final int column;
  final Rect rect;
  final List<String> nodes;
  final bool folded;
}

class MapCurve {
  MapCurve(this.edge, this.start, this.end, {this.side});
  Map<String, dynamic> edge;
  final Offset start, end;

  /// For two boxes of one column: how far right the bend goes.
  final double? side;
  double get middle => side ?? (start.dx + end.dx) / 2;
  Offset point(double t) {
    final u = 1 - t;
    return Offset(
      u * u * u * start.dx +
          3 * u * u * t * middle +
          3 * u * t * t * middle +
          t * t * t * end.dx,
      u * u * u * start.dy +
          3 * u * u * t * start.dy +
          3 * u * t * t * end.dy +
          t * t * t * end.dy,
    );
  }

  Offset get hook => point(.91);
  late final Path path = Path()
    ..moveTo(start.dx, start.dy)
    ..cubicTo(middle, start.dy, middle, end.dy, end.dx, end.dy);
  double distance(Offset point) {
    var best = double.infinity;
    var a = start;
    for (var i = 1; i <= 32; i++) {
      final b = this.point(i / 32), delta = b - a;
      final length = delta.dx * delta.dx + delta.dy * delta.dy;
      final t = length == 0
          ? 0.0
          : (((point - a).dx * delta.dx + (point - a).dy * delta.dy) / length)
                .clamp(0.0, 1.0);
      best = math.min(best, (point - (a + delta * t)).distance);
      a = b;
    }
    return best;
  }
}

/// Only configured links and a provider's actual model selection count.
/// Exclude availability, offers, and transient activity between agents.
Map<String, Set<String>> mapConnections(Map<String, dynamic> graph) {
  final chosen = graph['provider_models'] as Map? ?? const {};
  final connections = <String, Set<String>>{};
  for (final edge in (graph['edges'] as List? ?? const []).cast<Map>()) {
    final source = edge['source'] as String;
    final target = edge['target'] as String;
    if (!const {
          'uses',
          'mcp',
          'skills',
          'default',
          'live',
        }.contains(edge['kind']) &&
        !(edge['kind'] == 'serves' && chosen[source] == target)) {
      continue;
    }
    (connections[source] ??= {}).add(target);
    (connections[target] ??= {}).add(source);
  }
  return connections;
}

Map<String, int> mapPriorities(
  Map<String, dynamic> graph, {
  Map<String, Set<String>>? connections,
}) {
  final links = connections ?? mapConnections(graph);
  int priority(Map node) {
    final id = node['id'] as String;
    if (node['kind'] == 'more') return 3;
    if (node['status'] == 'missing' || node['status'] == 'not_installed') {
      return 2;
    }
    if (links.containsKey(id)) return 0;
    if (node['kind'] == 'cloud' ||
        id.startsWith('model:cloud:') ||
        node['kind'] == 'offer') {
      return 2;
    }
    return 1;
  }

  return {
    for (final node in (graph['nodes'] as List? ?? const []).cast<Map>())
      node['id'] as String: priority(node),
  };
}

class MapLayout {
  MapLayout(
    Map<String, dynamic> graph,
    Map<String, dynamic> saved, {
    double? top,
    bool smartCards = false,
    List<int>? columns,
    double viewportWidth = 0,
    Map<String, dynamic>? fullGraph,
    Map<String, MapCardLayout>? deferredOrder,
  }) {
    _columns = columns;
    connections = mapConnections(fullGraph ?? graph);
    _priority = (saved['priority_columns'] as List? ?? const [])
        .cast<String>()
        .toSet();
    if (_priority.isNotEmpty) {
      _ranks = mapPriorities(fullGraph ?? graph, connections: connections);
    }
    _edgesOf = (graph['edges'] as List? ?? const []).cast<Map>();
    _providerModelsRaw = graph['provider_models'] as Map?;
    bordered = (saved['card_border'] as Map?)?['on'] == true;

    // The shown columns sit in the middle of a wider window and grow to fill
    // the free space (column width 266..360). Cap the space between
    // columns and distribute excess equally at the outer edges.
    final count = columns?.length ?? 4;
    final shownColumns = columns ?? const [0, 1, 2, 3];
    final minNatural = 32.0 + count * 266.0 + math.max(0, count - 1) * 36.0;
    final wide = count > 0 && viewportWidth > minNatural;
    // The gap between two columns never drops below this, so that the lines
    // and their hooks keep room; what is left beyond it goes to the edges.
    var least = 36.0;
    if (!wide) {
      columnWidth = 266.0;
    } else {
      final room = count > 1
          ? (viewportWidth - 32.0 - count * 266.0) / (count - 1)
          : 240.0;
      final gap = math
          .min(viewportWidth * 0.12, room)
          .floorToDouble()
          .clamp(36.0, 240.0);
      columnWidth = ((viewportWidth - 32.0 - (count - 1) * gap) / count)
          .floorToDouble()
          .clamp(266.0, 360.0);
      least = math.min(gap, 140.0);
    }
    boxWidth = columnWidth - 24.0;
    // A width set by the user, else its default, else the automatic one.
    final current = saved['column_widths'] as Map? ?? const {};
    final defaults = saved['column_defaults'] as Map? ?? const {};
    for (var i = 0; i < mapColumnKeys.length; i++) {
      final width =
          (current[mapColumnKeys[i]] ?? defaults[mapColumnKeys[i]]) as num?;
      if (width != null) {
        _widths[i] = width.toDouble().clamp(
          mapColumnMinWidth,
          mapColumnMaxWidth,
        );
      }
    }
    final widths = shownColumns.fold<double>(
      0,
      (sum, c) => sum + columnWidthOf(c),
    );
    columnGap = wide
        ? math.max(
            least,
            ((viewportWidth - widths) / (count + 1)).floorToDouble().clamp(
              36.0,
              144.0,
            ),
          )
        : 36.0;
    final natural = 32.0 + widths + math.max(0, count - 1) * columnGap;
    final span = viewportWidth;
    _inset = count == 0 || span <= natural
        ? 0
        : ((span - natural) / 2).floorToDouble();
    _sized = count > 0 && (viewportWidth >= minNatural || _inset > 0);
    final startTop = top ?? (smartCards ? 156.0 : 106.0);
    _geometry = mapGeometry(graph);
    for (final node
        in (graph['nodes'] as List? ?? []).cast<Map<String, dynamic>>()) {
      nodes[node['id'] as String] = node;
    }
    final grouped = <String, List<String>>{};
    for (final node in nodes.values) {
      final id = '${node['column']}:${node['kind']}:${node['group'] ?? ''}';
      grouped.putIfAbsent(id, () => []).add(node['id'] as String);
      cardOf[node['id'] as String] = id;
    }
    final cardOrder = (saved['card_order'] as List? ?? []).cast<String>();
    const localAgents = '1:agent:local';
    final keys = grouped.keys.toList()
      ..sort((a, b) {
        final col = (nodes[grouped[a]!.first]!['column'] as int).compareTo(
          nodes[grouped[b]!.first]!['column'] as int,
        );
        if (col != 0) return col;
        if (priorityColumn(nodes[grouped[a]!.first]!['column'] as int)) {
          final aMore = nodes[grouped[a]!.first]!['kind'] == 'more';
          final bMore = nodes[grouped[b]!.first]!['kind'] == 'more';
          if (aMore != bMore) return aMore ? 1 : -1;
        }
        final ai = cardOrder.indexOf(a), bi = cardOrder.indexOf(b);
        final saved = (ai < 0 ? 10000 : ai).compareTo(bi < 0 ? 10000 : bi);
        if (saved != 0) return saved;
        // Not placed by hand: the online agents above the local ones.
        return (a == localAgents ? 1 : 0).compareTo(b == localAgents ? 1 : 0);
      });
    final heights = <int, double>{};
    // A card set to "only what is used" leaves out boxes with no line.
    final usedOnly = {
      ...(saved['used_only'] as List? ?? const []).cast<String>(),
    };
    final linked = <String>{
      // Only real connections: a model merely present in a provider's folder
      // or catalog ("serves") does not count, nor does an offer; a
      // provider's chosen model does.
      for (final e in (graph['edges'] as List? ?? []).cast<Map>())
        if (e['kind'] != 'offer' &&
            (e['kind'] != 'serves' ||
                (graph['provider_models'] as Map?)?[e['source']] ==
                    e['target'])) ...[
          '${e['source']}',
          '${e['target']}',
        ],
      ...(saved['pins'] as List? ?? const []).cast<String>(),
      // Just switched on (its add-on): shown like a pinned box.
      ...(graph['fresh'] as List? ?? const []).cast<String>(),
    };
    final missing = (graph['missing'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    // Programs to install: an agent in the online agents card (the local one
    // when there is no other), a local LLM in the local providers card (the
    // online one when there is no other).
    String? cardFor(List<String> choices) =>
        choices.where(grouped.containsKey).firstOrNull;
    final installCards = <String, List<Map<String, dynamic>>>{};
    for (final item in missing) {
      final card = item['kind'] == 'runtime'
          ? cardFor(['2:runtime:', '2:cloud:'])
          : cardFor(['1:agent:', localAgents]);
      if (card != null) installCards.putIfAbsent(card, () => []).add(item);
    }
    for (final id in keys) {
      final order = ((saved['order'] as Map?)?[id] as List? ?? [])
          .cast<String>();
      final members = grouped[id]!;
      final column = nodes[members.first]!['column'] as int;
      final available = members.toSet();
      // Keep newly discovered items in source order, even for large groups.
      final manual = [
        for (final item in order)
          if (available.remove(item)) item,
        ...available,
      ];
      final previous = deferredOrder?[id]?.all.toSet();
      final full = priorityColumn(column) && previous != null
          ? [
              ...previous.where(manual.contains),
              ...manual.where((item) => !previous.contains(item)),
            ]
          : priorityColumn(column)
          ? [
              for (var rank = 0; rank <= 3; rank++)
                for (final item in manual)
                  if (_ranks[item] == rank) item,
            ]
          : manual;
      final ids = usedOnly.contains(id)
          ? full.where(linked.contains).toList()
          : full;
      final folded = (saved['collapsed'] as List? ?? []).contains(id);
      final origin = Offset(columnX(column), heights[column] ?? startTop);
      final first = nodes[grouped[id]!.first]!;
      // Last in an MCP, skills or local model folder card: add card(s).
      final cardAdds = _addsOf(first['kind'] as String?, full);
      final visibleAdds = !folded && ids.isNotEmpty
          ? cardAdds
          : const <(String, String)>[];
      final toInstall =
          installCards.containsKey(id) && !folded && ids.isNotEmpty
          ? installCards[id]!
          : const <Map<String, dynamic>>[];
      // An empty card is as tall as a folded one: its header still fits.
      final height = folded || ids.isEmpty
          ? 38.0
          : 32 +
                ids.length * mapRowStep +
                visibleAdds.length * mapAddStep +
                toInstall.length * mapAddStep;
      final rect = origin & Size(columnWidthOf(column), height);
      const labels = {
        'agent': 'Agents',
        'runtime': 'Providers',
        'cloud': 'Online',
        'model': 'Models',
        'mcp': 'MCP servers',
        'skills': 'Skills',
      };
      final addEntries = [
        for (var i = 0; i < visibleAdds.length; i++)
          (
            Rect.fromLTWH(
              origin.dx + 12,
              origin.dy +
                  32 +
                  ids.length * mapRowStep +
                  toInstall.length * mapAddStep +
                  i * mapAddStep,
              columnWidthOf(column) - 24.0,
              mapAddHeight,
            ),
            visibleAdds[i].$1,
            visibleAdds[i].$2,
          ),
      ];
      cards[id] = MapCardLayout(
        id,
        column,
        first['kind'] == 'agent'
            ? first['group'] == 'local'
                  ? 'Local agents'
                  : 'Online agents'
            : (first['group'] as String? ?? '').isNotEmpty
            ? first['group'] as String
            : labels[first['kind']] ?? first['kind'] as String,
        rect,
        ids,
        folded,
        all: full,
        add: addEntries.isEmpty ? null : addEntries.first.$1,
        addKind: addEntries.isEmpty ? '' : addEntries.first.$2,
        addTarget: addEntries.isEmpty ? '' : addEntries.first.$3,
        adds: addEntries,
        missing: [
          for (var i = 0; i < toInstall.length; i++)
            (
              Rect.fromLTWH(
                origin.dx + 12,
                origin.dy + 32 + ids.length * mapRowStep + i * mapAddStep,
                columnWidthOf(column) - 24.0,
                mapAddHeight,
              ),
              toInstall[i],
            ),
        ],
      );
      heights[column] = math.max(heights[column] ?? startTop, rect.bottom + 18);
      if (!folded) {
        for (var i = 0; i < ids.length; i++) {
          boxes[ids[i]] = Rect.fromLTWH(
            origin.dx + 12,
            origin.dy + 38 + i * mapRowStep,
            columnWidthOf(column) - 24.0,
            mapBoxHeight,
          );
        }
      }
    }
    // Installed local LLMs with 0 models on the map still get a Local models
    // card in column 3 with one "+ Add model" row each.
    if (shownColumns.contains(3)) {
      final servedRuntimes = <String>{
        for (final e in _edgesOf)
          if (e['kind'] == 'serves' &&
              '${e['source']}'.startsWith('runtime:') &&
              nodes.containsKey(e['target']) &&
              nodes[e['target']]!['column'] == 3)
            '${e['source']}'.substring('runtime:'.length),
      };
      final emptyRuntimes = <String>[
        for (final n in nodes.values)
          if (n['kind'] == 'runtime' &&
              n['status'] != 'missing' &&
              n['status'] != 'not_installed')
            if ('${n['id']}'.startsWith('runtime:') &&
                !servedRuntimes.contains(
                  '${n['id']}'.substring('runtime:'.length),
                ))
              '${n['id']}'.substring('runtime:'.length),
      ];
      if (emptyRuntimes.isNotEmpty) {
        const id = '3:model:local';
        final folded = (saved['collapsed'] as List? ?? []).contains(id);
        final origin = Offset(columnX(3), heights[3] ?? startTop);
        final height = folded ? 38.0 : 32 + emptyRuntimes.length * mapAddStep;
        final rect = origin & Size(columnWidthOf(3), height);
        final addEntries = folded
            ? const <(Rect, String, String)>[]
            : [
                for (var i = 0; i < emptyRuntimes.length; i++)
                  (
                    Rect.fromLTWH(
                      origin.dx + 12,
                      origin.dy + 32 + i * mapAddStep,
                      columnWidthOf(3) - 24.0,
                      mapAddHeight,
                    ),
                    'model',
                    emptyRuntimes[i],
                  ),
              ];
        cards[id] = MapCardLayout(
          id,
          3,
          'Local models',
          rect,
          const [],
          folded,
          all: const [],
          add: addEntries.isEmpty ? null : addEntries.first.$1,
          addKind: addEntries.isEmpty ? '' : addEntries.first.$2,
          addTarget: addEntries.isEmpty ? '' : addEntries.first.$3,
          adds: addEntries,
        );
        heights[3] = math.max(heights[3] ?? startTop, rect.bottom + 18);
      }
    }
    allEdges.addAll(
      (graph['edges'] as List? ?? []).cast<Map<String, dynamic>>(),
    );
    for (final e in allEdges) {
      // One line per step: agent → provider → model. A model an agent uses
      // through its provider hangs off that provider; a model nobody uses
      // has no line (being in a folder or catalog is not a connection).
      if (e['kind'] == 'serves' && !modelsInUse.contains(e['target'])) continue;
      // A model the agent's picker could choose from an online provider is
      // no connection either: skills/MCP → agent → provider → model only.
      if (e['kind'] == 'offer') continue;
      if (viaProvider(e)) continue;
      final a = boxes[e['source']], b = boxes[e['target']];
      if (a == null || b == null) continue;
      if (e['kind'] == agentLink) {
        // Both agents in one column: a bend on the right of their boxes.
        curves.add(
          MapCurve(
            e,
            Offset(a.right, a.center.dy),
            Offset(b.right, b.center.dy),
            side: math.max(a.right, b.right) + 22,
          ),
        );
        continue;
      }
      final forward = a.center.dx <= b.center.dx;
      curves.add(
        MapCurve(
          e,
          Offset(forward ? a.right : a.left, a.center.dy),
          Offset(forward ? b.left : b.right, b.center.dy),
        ),
      );
    }
  }
  late final Object _geometry;
  late Map<String, Set<String>> connections;
  late final Set<String> _priority;
  late final Map<String, int> _ranks;

  bool priorityColumn(int column) => _priority.contains(mapColumnKeys[column]);

  /// Visible card edges, independent of the canvas's minimum size, blank
  /// scroll padding, and the window width used to lay out columns.
  Rect get contentBounds {
    final shown = _columns ?? const [0, 1, 2, 3];
    if (shown.isEmpty) return Rect.zero;
    return Rect.fromLTRB(
      columnX(shown.first),
      8,
      columnX(shown.last) + columnWidthOf(shown.last),
      cards.values.fold<double>(
        94,
        (bottom, c) => math.max(bottom, c.rect.bottom),
      ),
    );
  }

  /// What a card's add card(s) add: MCP servers and skills always; models
  /// for each local LLM serving this folder (online models are not downloaded).
  List<(String, String)> _addsOf(String? kind, List<String> ids) {
    if (kind == 'mcp' || kind == 'skills') return [(kind!, '')];
    if (kind != 'model') return const [];
    final members = ids.toSet();
    final found = <String>[];
    for (final e in _edgesOf) {
      final source = '${e['source']}';
      if (e['kind'] == 'serves' &&
          source.startsWith('runtime:') &&
          members.contains(e['target'])) {
        final key = source.substring('runtime:'.length);
        if (!found.contains(key)) found.add(key);
      }
    }
    return [for (final key in found) ('model', key)];
  }

  /// Refresh metadata without losing boxes, curves or their cached paths.
  bool updateGraph(
    Map<String, dynamic> graph, {
    Map<String, dynamic>? fullGraph,
  }) {
    if (!sameMapJson(_geometry, mapGeometry(graph))) return false;
    final links = mapConnections(fullGraph ?? graph);
    if (_priority.isNotEmpty &&
        !sameMapJson(
          _ranks,
          mapPriorities(fullGraph ?? graph, connections: links),
        )) {
      return false;
    }
    connections = links;
    nodes
      ..clear()
      ..addEntries(
        (graph['nodes'] as List).cast<Map<String, dynamic>>().map(
          (n) => MapEntry(n['id'] as String, n),
        ),
      );
    allEdges
      ..clear()
      ..addAll((graph['edges'] as List).cast<Map<String, dynamic>>());
    final edges = {for (final e in allEdges) edgeKey(e): e};
    for (final curve in curves) {
      curve.edge = edges[edgeKey(curve.edge)]!;
    }
    return true;
  }

  final nodes = <String, Map<String, dynamic>>{}, cardOf = <String, String>{};
  final boxes = <String, Rect>{}, cards = <String, MapCardLayout>{};
  final curves = <MapCurve>[];
  final allEdges = <Map<String, dynamic>>[];

  /// The columns shown, in order (null: all); hidden ones leave no gap.
  List<int>? _columns;
  late final List<Map> _edgesOf;
  late final double columnWidth, columnGap, boxWidth;
  double _inset = 0;
  bool _sized = false;
  final _widths = <int, double>{};

  double columnWidthOf(int column) => _widths[column] ?? columnWidth;

  double columnX(int column) {
    final shown = _columns ?? const [0, 1, 2, 3];
    final slot = shown.indexOf(column);
    if (slot < 0) return _inset + 16 + column * (columnWidth + columnGap);
    var x = _inset + 16;
    for (var i = 0; i < slot; i++) {
      x += columnWidthOf(shown[i]) + columnGap;
    }
    return x;
  }

  Size get size => Size(
    math.max(
      switch (_columns) {
        [] => 0,
        null || [_, _, _, _] when !_sized => 1250,
        final shown =>
          columnX(shown == null ? 3 : shown.last) +
              columnWidthOf(shown == null ? 3 : shown.last) +
              (_sized ? 16 : 48),
      },
      cards.values.fold<double>(0, (v, c) => math.max(v, c.rect.right)) +
          (_sized ? 16 : 48),
    ),
    math.max(
      650,
      cards.values.fold<double>(0, (v, c) => math.max(v, c.rect.bottom)) + 48,
    ),
  );
  String? nodeAt(Offset point) => boxes.entries
      .where((e) => e.value.contains(point))
      .map((e) => e.key)
      .firstOrNull;

  /// Borders around the cards are on: lines show only between cards.
  bool bordered = false;

  bool insideCard(Offset point) =>
      bordered && cards.values.any((c) => c.rect.contains(point));

  /// Where a line's hook sits: near its end, but where the line shows.
  Offset hookOf(MapCurve curve) {
    if (!bordered || curve.edge['kind'] == agentLink) return curve.hook;
    for (var t = .91; t > .09; t -= .02) {
      final point = curve.point(t);
      if (!insideCard(point)) return point;
    }
    return curve.hook;
  }

  MapCurve? lineAt(Offset point, {double tolerance = 9}) {
    if (insideCard(point)) return null; // the line is not drawn there
    MapCurve? result;
    var distance = tolerance;
    for (final curve in curves) {
      if (curve.edge['kind'] == agentLink) continue; // shown, never edited
      final d = curve.distance(point);
      if (d < distance) {
        result = curve;
        distance = d;
      }
    }
    return result;
  }

  MapCurve? hookAt(Offset point, Set<String> selected) => curves
      .where(
        (c) =>
            movable(c.edge) &&
            (selected.contains(c.edge['source']) ||
                selected.contains(c.edge['target'])) &&
            (hookOf(c) - point).distance <= 12,
      )
      .firstOrNull;
  bool movable(Map<String, dynamic> edge) =>
      '${edge['fixed'] ?? ''}'.isEmpty &&
      // Drawn as provider → model instead: that line is the one to move.
      !viaProvider(edge) &&
      (nodes[edge['source']]?['kind'] == 'agent' &&
              [
                'uses',
                'available',
                'mcp',
                'skills',
                'failed',
                'default',
              ].contains(edge['kind']) ||
          // A provider's line to a model in use: move it to another model of
          // that provider (every agent that uses it switches).
          edge['kind'] == 'serves' && modelsInUse.contains(edge['target']));

  /// An agent's model line that runs through the agent's own line to the
  /// model's provider: drawn as provider → model instead.
  bool viaProvider(Map e) {
    if (e['kind'] != 'default') return false;
    final provider = providerFor('${e['target']}');
    return provider != null &&
        allEdges.any(
          (p) =>
              p['source'] == e['source'] &&
              p['target'] == provider &&
              const {'uses', 'available', 'failed'}.contains(p['kind']),
        );
  }

  /// Models some agent uses through their provider, live-running models, and
  /// each provider's own choice (Settings › provider_models) when served.
  late final Set<String> modelsInUse = {
    for (final e in allEdges)
      if (viaProvider(e)) '${e['target']}',
    for (final e in allEdges)
      if (e['kind'] == 'serves' && nodes[e['target']]?['status'] == 'running')
        '${e['target']}',
    ...chosenModels,
  };

  /// A provider's chosen model that it really serves.
  late final Set<String> chosenModels = {
    for (final e in allEdges)
      if (e['kind'] == 'serves' && providerModels[e['source']] == e['target'])
        '${e['target']}',
  };
  Map? _providerModelsRaw;
  late final Map<String, String> providerModels = {
    for (final e in (_providerModelsRaw ?? const {}).entries)
      '${e.key}': '${e.value}',
  };
  String? providerFor(String model) => allEdges
      .where((e) => e['kind'] == 'serves' && e['target'] == model)
      .map((e) => e['source'] as String)
      .firstOrNull;
  bool connected(String agent, String provider) => allEdges.any(
    (e) =>
        e['source'] == agent &&
        e['target'] == provider &&
        ['uses', 'available', 'offer'].contains(e['kind']),
  );

  /// An agent's own online provider (the core's own_provider): the one
  /// drawing the agent onto signs in to.
  bool ownProvider(String agent, String provider) =>
      '${nodes[agent]?['own_provider'] ?? ''}' == provider;

  /// The app can start the agent's sign-in at its own provider (the core's
  /// own_login, as Ask AI's): without, a drop there would sign nothing in.
  bool ownLogin(String agent) => nodes[agent]?['own_login'] == true;
  bool targetOk(String source, String target, {Map<String, dynamic>? moving}) {
    final a = nodes[source], b = nodes[target];
    if (a == null ||
        b == null ||
        source == target ||
        b['status'] == 'missing') {
      return false;
    }
    if (moving != null) {
      final old = nodes[moving['target']];
      if (target == moving['target']) return false;
      if (a['kind'] == 'agent' && old?['kind'] == 'runtime') {
        return b['kind'] == 'runtime';
      }
      if (old?['kind'] == 'model') {
        return b['kind'] == 'model' &&
            providerFor(target) == providerFor(moving['target'] as String);
      }
      return false;
    }
    if (a['kind'] == 'agent' &&
        ['mcp', 'skills', 'runtime'].contains(b['kind'])) {
      return true;
    }
    if (b['kind'] == 'agent' &&
        ['mcp', 'skills', 'runtime'].contains(a['kind'])) {
      return a['status'] != 'missing';
    }
    // An online provider takes only the agent it belongs to (a sign-in);
    // another provider an agent can use is chosen through its models.
    if (a['kind'] == 'agent' && b['kind'] == 'cloud') {
      return ownProvider(source, target) && ownLogin(source);
    }
    if (b['kind'] == 'agent' && a['kind'] == 'cloud') {
      return ownProvider(target, source) && ownLogin(target);
    }
    if (['runtime', 'cloud'].contains(a['kind']) && b['kind'] == 'model') {
      return providerFor(target) == source;
    }
    final agent = a['kind'] == 'agent'
        ? source
        : b['kind'] == 'agent'
        ? target
        : null;
    final model = a['kind'] == 'model'
        ? source
        : b['kind'] == 'model'
        ? target
        : null;
    return agent != null &&
        model != null &&
        providerFor(model) != null &&
        connected(agent, providerFor(model)!);
  }

  (int, Rect) cardDrop(String id, double y) {
    final card = cards[id]!;
    final colCards = [
      for (final c in cards.values)
        if (c.column == card.column) c,
    ];
    final current = colCards.indexOf(card);
    final index = [
      for (final other in colCards)
        if (other.id != id &&
            (other.rect.top < card.rect.top
                ? y >= other.rect.bottom
                : y > other.rect.top))
          other,
    ].length;
    final lineY = index > current
        ? colCards[index].rect.bottom + 9
        : colCards[index].rect.top - 9;
    return (
      index,
      Rect.fromLTWH(card.rect.left, lineY - 1, card.rect.width, 2),
    );
  }

  /// While a card is dragged: a line in every gap of its column it can go
  /// to (above each other card and below the last), top to bottom.
  List<Rect> cardGaps(String id) {
    final card = cards[id]!;
    final others = [
      for (final c in cards.values)
        if (c.column == card.column && c.id != id) c.rect,
    ];
    return _gaps(others, card.rect.left, card.rect.width, 9);
  }

  /// A box dragged inside its card to [y] (board coordinates): its new place
  /// among the card's other shown boxes (0 = first) and the line there; null
  /// for a box alone in its card.
  (int, Rect)? boxDrop(String id, double y) {
    final others = _siblings(id);
    if (others.isEmpty) return null;
    final index = others.where((r) => r.center.dy < y).length;
    return (index, boxGaps(id)[index]);
  }

  /// While a box is dragged: a line at every place in its card it can go to
  /// (above each other box and below the last), top to bottom.
  List<Rect> boxGaps(String id) {
    final rect = boxes[id]!;
    return _gaps(
      _siblings(id),
      rect.left,
      rect.width,
      (mapRowStep - mapBoxHeight) / 2,
    );
  }

  List<Rect> _siblings(String id) => [
    for (final other in cards[cardOf[id]]!.nodes)
      if (other != id && boxes[other] != null) boxes[other]!,
  ];

  static List<Rect> _gaps(
    List<Rect> others,
    double left,
    double width,
    double half,
  ) {
    if (others.isEmpty) return const [];
    return [
      for (final r in others) Rect.fromLTWH(left, r.top - half - 1, width, 2),
      Rect.fromLTWH(left, others.last.bottom + half - 1, width, 2),
    ];
  }
}

Map<String, dynamic> reorderMapBox(
  Map<String, dynamic> saved,
  MapLayout layout,
  String id,
  int index,
) {
  final card = layout.cardOf[id]!;
  if (layout.priorityColumn(layout.cards[card]!.column)) return saved;
  final shown = layout.cards[card]!.nodes;
  final ids = [...shown]..remove(id);
  ids.insert(index.clamp(0, ids.length), id);
  // Boxes a used-only card leaves out keep their places between the others.
  final all = [...layout.cards[card]!.all];
  var next = 0;
  for (var i = 0; i < all.length; i++) {
    if (shown.contains(all[i])) all[i] = ids[next++];
  }
  return {
    ...saved,
    'order': {...?saved['order'] as Map?, card: all},
  };
}

Map<String, dynamic> reorderMapCard(
  Map<String, dynamic> saved,
  MapLayout layout,
  String id,
  int index,
) {
  final card = layout.cards[id]!;
  if (layout.priorityColumn(card.column)) return saved;
  final colCards = [
    for (final c in layout.cards.values)
      if (c.column == card.column && c.id != id) c.id,
  ];
  colCards.insert(index.clamp(0, colCards.length), id);
  return {
    for (final e in saved.entries)
      if (e.key != 'cards') e.key: e.value,
    'card_order': [
      // A hidden column's cards are not in the layout: keep their order.
      for (final c in saved['card_order'] as List? ?? const [])
        if (!layout.cards.containsKey(c)) c,
      for (final c in layout.cards.values)
        if (c.column != card.column) c.id,
      ...colCards,
    ],
  };
}
