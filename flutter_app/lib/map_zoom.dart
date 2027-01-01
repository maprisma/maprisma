import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A map that fits its window registers here how to fit again.
final mapFit = Expando<VoidCallback>('mapFit');

/// Whether the user has zoomed a controller away from its fitted scale.
final mapUserZoomed = Expando<bool>('mapUserZoomed');

// Keep the area chosen with the zoom controls in scene units. Repeated
// resizes through either scale limit must not change this reference.
final _visibleArea = Expando<Size>('mapVisibleArea');

/// A map without its own fit state registers here to clamp and save after zoom.
final mapClamp = Expando<VoidCallback>('mapClamp');

/// Layout and zoom share the same bounds. The inspector and toolbar live
/// outside the viewer and therefore never enter this coordinate system.
typedef MapFrame = ({Size viewport, Rect bounds});
final mapFrame = Expando<MapFrame>('mapFrame');

/// Center a fitting axis. A larger axis can be dragged to either edge,
/// including a little space for reaching controls at the bottom and right.
Offset _clampMap(MapFrame frame, double scale, Offset offset) {
  final (:viewport, :bounds) = frame;
  double axis(double value, double view, double start, double end, double pad) {
    if ((end - start) * scale <= view) {
      return (view - (start + end) * scale) / 2;
    }
    return value.clamp(view - (end + 120) * scale, (pad - start) * scale);
  }

  return Offset(
    axis(offset.dx, viewport.width, bounds.left, bounds.right, 16),
    axis(offset.dy, viewport.height, bounds.top, bounds.bottom, 8),
  );
}

void _placeMap(
  TransformationController controller,
  double scale,
  Offset offset,
) {
  final frame = mapFrame[controller];
  if (frame != null) offset = _clampMap(frame, scale, offset);
  final matrix = Matrix4.diagonal3Values(scale, scale, 1)
    ..setTranslationRaw(offset.dx, offset.dy, 0);
  if (matrix != controller.value) controller.value = matrix;
}

/// AI Map fits the selected cards in both directions. The read-only
/// System Map keeps its width fit and vertical scrolling.
double _fitScale(MapFrame frame) => math
    .min(
      frame.viewport.width / (frame.bounds.width + 32),
      frame.viewport.height / (frame.bounds.height + 16),
    )
    .clamp(0.0, 1.0);

/// Reframe after layout, keeping the previous centre during manual zoom.
void frameMap(
  TransformationController controller,
  MapFrame frame, {
  bool reset = false,
  bool fitHeight = false,
}) {
  if (frame.viewport.isEmpty) return;
  final old = mapFrame[controller];
  if (!reset && old == frame) return;
  mapFrame[controller] = frame;
  // A supplied controller can already carry a requested scale (e.g. the
  // benchmark). Once auto-fitting, keep fitting across remounts.
  if (reset) {
    mapUserZoomed[controller] = false;
    _visibleArea[controller] = null;
  }
  mapUserZoomed[controller] ??= controller.value.entry(0, 0) != 1;
  final zoomed = mapUserZoomed[controller] == true;
  final width = frame.viewport.width;
  final double scale = switch ((zoomed, _visibleArea[controller])) {
    (false, _) when fitHeight => _fitScale(frame),
    (false, _) => (width / (frame.bounds.width + 32)).clamp(.3, 1.0),
    (true, final area?) =>
      math
          .min(width / area.width, frame.viewport.height / area.height)
          .clamp(math.min(.3, _fitScale(frame)), 2.0)
          .toDouble(),
    (true, null) => controller.value.entry(0, 0),
  };
  final now = controller.value.getTranslation();
  var offset = reset ? Offset.zero : Offset(now.x, now.y);
  if (!reset && old != null && old.viewport != frame.viewport) {
    final point = controller.toScene(old.viewport.center(Offset.zero));
    offset = frame.viewport.center(Offset.zero) - point * scale;
    if (!zoomed && now.y >= 0) offset = Offset(offset.dx, 0);
  }
  _placeMap(controller, scale, offset);
}

void scrollMap(TransformationController controller, Offset delta) {
  final now = controller.value.getTranslation();
  _placeMap(
    controller,
    controller.value.entry(0, 0),
    Offset(now.x, now.y) - delta,
  );
}

/// Small touchpad deltas give small steps. Opposite ticks cancel each other.
void zoomMapByWheel(TransformationController controller, double dy) {
  zoomMap(controller, math.pow(1.25, (-dy / 100).clamp(-1, 1)).toDouble());
}

/// Toolbar, mouse and keyboard zoom around the same viewport centre.
void zoomMap(TransformationController controller, double factor) {
  if (factor == 0) {
    mapUserZoomed[controller] = false;
    _visibleArea[controller] = null;
    final fit = mapFit[controller];
    fit == null ? controller.value = Matrix4.identity() : fit();
    mapClamp[controller]?.call();
    return;
  }
  final scale = controller.value.entry(0, 0); // x scale (no rotation)
  final frame = mapFrame[controller];
  final minimum = frame == null ? .3 : math.min(.3, _fitScale(frame));
  final next = (scale * factor).clamp(minimum, 2.0);
  if (next == scale) return;
  mapUserZoomed[controller] = true;
  _visibleArea[controller] = frame == null ? null : frame.viewport / next;
  final center = frame?.viewport.center(Offset.zero) ?? Offset.zero;
  final point = controller.toScene(center);
  _placeMap(controller, next, center - point * next);
  mapClamp[controller]?.call();
}

class MapZoomControl extends StatelessWidget {
  const MapZoomControl({super.key, required this.controller, required this.tr});
  final TransformationController controller;
  final String Function(String) tr;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        key: const ValueKey('map-zoom-out'),
        visualDensity: VisualDensity.compact,
        tooltip: tr('Zoom out'),
        icon: const Icon(Icons.remove),
        onPressed: () => zoomMap(controller, .8),
      ),
      SizedBox(
        width: 56,
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) => Text(
            '${(controller.value.entry(0, 0) * 100).round()} %',
            key: const ValueKey('map-zoom-value'),
            textAlign: TextAlign.center,
            softWrap: false,
          ),
        ),
      ),
      IconButton(
        key: const ValueKey('map-zoom-in'),
        visualDensity: VisualDensity.compact,
        tooltip: tr('Zoom in'),
        icon: const Icon(Icons.add),
        onPressed: () => zoomMap(controller, 1.25),
      ),
      IconButton(
        key: const ValueKey('map-zoom-fit'),
        visualDensity: VisualDensity.compact,
        tooltip: tr('Fit to window'),
        icon: const Icon(Icons.fit_screen),
        onPressed: () => zoomMap(controller, 0),
      ),
    ],
  );
}
