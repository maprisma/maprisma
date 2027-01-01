import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/map_static_cache.dart';
import 'package:material_ui/material_ui.dart';

/// Route transitions can have their own snapshots outside the map.
Finder mapSnapshot() => find.descendant(
  of: find.byType(MapStaticCache),
  matching: find.byType(SnapshotWidget),
);

/// The control provides its own label. Flutter's byTooltip looks for the
/// SDK Tooltip or a RawTooltip semantics message, neither of which is present.
Finder visualTooltip(String message) => find.byWidgetPredicate(
  (widget) =>
      widget is Tooltip &&
      widget.excludeFromSemantics == true &&
      widget.message == message,
  description: 'visual tooltip "$message"',
);
