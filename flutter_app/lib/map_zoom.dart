import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The three map views by screen share (or fallback window width).
enum MapViewSize {
  small,
  medium,
  max;

  bool allows(int column) => switch (this) {
    MapViewSize.small => column == 1 || column == 2,
    MapViewSize.medium => column == 1 || column == 2 || column == 3,
    MapViewSize.max => true,
  };
}

MapViewSize mapViewSizeFor({
  required double windowWidth,
  required double displayWidth,
}) {
  if (displayWidth <= 0 || displayWidth < windowWidth) {
    if (windowWidth < 1150) return MapViewSize.small;
    if (windowWidth < 1600) return MapViewSize.medium;
    return MapViewSize.max;
  }
  final share = windowWidth / displayWidth;
  if (share <= 0.55) return MapViewSize.small;
  if (share <= 0.80) return MapViewSize.medium;
  return MapViewSize.max;
}

/// The display's width in the window's logical pixels. The Linux embedder
/// reports Display.size already logical (a 3840 px screen at scale 2 gives
/// 1920 and ratio 2), other platforms physical.
double displayWidthIn(Size size, double ratio, TargetPlatform platform) =>
    platform == TargetPlatform.linux || ratio <= 0
    ? size.width
    : size.width / ratio;

double mapDisplayWidthOf(BuildContext context) {
  final platform = defaultTargetPlatform;
  if (platform != TargetPlatform.linux && platform != TargetPlatform.macOS) {
    return 0; // desktop only; the widths decide
  }
  final display = View.of(context).display;
  return displayWidthIn(display.size, display.devicePixelRatio, platform);
}

/// A map that fits its window registers here how to fit again.
final mapFit = Expando<VoidCallback>('mapFit');

/// Whether the user has zoomed a controller away from its fitted scale.
final mapUserZoomed = Expando<bool>('mapUserZoomed');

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

/// Reframe on entry, fit or resize. Keep the scrolled position on ordinary
/// refreshes; a deliberate fit starts a tall map at its top.
void frameMap(
  TransformationController controller,
  MapFrame frame, {
  bool reset = false,
}) {
  final old = mapFrame[controller];
  if (!reset && old == frame) return;
  mapFrame[controller] = frame;
  // A supplied controller can already carry a requested scale (e.g. the
  // benchmark). Once auto-fitting, keep fitting across remounts.
  mapUserZoomed[controller] ??= controller.value.entry(0, 0) != 1;
  final zoomed = mapUserZoomed[controller] == true && !reset;
  final scale = zoomed
      ? controller.value.entry(0, 0)
      : (frame.viewport.width / (frame.bounds.width + 32)).clamp(.3, 1.0);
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

/// Zoom on the map itself: the mouse wheel scrolls it, these buttons and
/// Ctrl+Plus / Ctrl+Minus / Ctrl+0 zoom it (within 30–200 %).
void zoomMap(TransformationController controller, double factor) {
  if (factor == 0) {
    mapUserZoomed[controller] = false;
    final fit = mapFit[controller];
    fit == null ? controller.value = Matrix4.identity() : fit();
    mapClamp[controller]?.call();
    return;
  }
  mapUserZoomed[controller] = true;
  final scale = controller.value.entry(0, 0); // x scale (no rotation)
  final next = (scale * factor).clamp(0.3, 2.0);
  final frame = mapFrame[controller];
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
