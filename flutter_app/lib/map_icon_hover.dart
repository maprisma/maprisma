import 'package:material_ui/material_ui.dart';

import 'app_theme.dart' show windowBorderColor;
import 'map_layout.dart' show mapColor;

const defaultHoverColor = '#bdbdbd';
const windowHoverColor = 'theme:window';

Color mapHoverColor(String? value, ColorScheme colors) =>
    value == windowHoverColor
    ? windowBorderColor(colors)
    : mapColor(value ?? defaultHoverColor, colors) ?? const Color(0xffbdbdbd);

/// Scope hover feedback to map cards, including their injected action buttons.
/// Smart cards, connection handles and the rest of the app keep their own theme.
class MapCardLayer extends StatelessWidget {
  const MapCardLayer({
    super.key,
    required this.highlightIcons,
    this.hoverColor,
    required this.children,
  });
  final bool highlightIcons;
  final String? hoverColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = IconButtonTheme.of(context);
    return IconButtonTheme(
      data: highlightIcons
          ? IconButtonThemeData(style: mapIconButtonStyle.merge(theme.style))
          : theme,
      child: _HoverPreference(
        color: highlightIcons
            ? mapHoverColor(hoverColor, Theme.of(context).colorScheme)
            : null,
        child: Stack(children: children),
      ),
    );
  }
}

class _HoverPreference extends InheritedWidget {
  const _HoverPreference({required this.color, required super.child});
  final Color? color;

  static Color? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HoverPreference>()?.color;

  @override
  bool updateShouldNotify(_HoverPreference oldWidget) =>
      color != oldWidget.color;
}

/// Keep the disc centred on the glyph without changing its hit area.
Widget _highlight(BuildContext context, Widget icon, double diameter) {
  final color = _HoverPreference.of(context);
  if (color == null) return icon;
  final light = color.computeLuminance() > .179;
  // Preserve the usual icon when the disc matches the surface brightness.
  // On the opposite background, keep explicit icon and badge colours legible.
  final invert = light == (Theme.of(context).brightness == Brightness.dark);
  return Stack(
    alignment: Alignment.center,
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      Positioned(
        width: diameter,
        height: diameter,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
        ),
      ),
      if (invert)
        ColorFiltered(
          colorFilter: light
              ? const ColorFilter.mode(Color(0xff444444), BlendMode.modulate)
              : const ColorFilter.mode(Colors.white, BlendMode.srcIn),
          child: icon,
        )
      else
        icon,
    ],
  );
}

/// Keep Material's keyboard and press feedback. Only replace its hover fill.
const mapIconButtonStyle = ButtonStyle(
  overlayColor: WidgetStateProperty<Color?>.fromMap({
    WidgetState.pressed: null,
    WidgetState.focused: null,
    WidgetState.hovered: Colors.transparent,
  }),
  foregroundBuilder: _buttonIcon,
);

Widget _buttonIcon(
  BuildContext context,
  Set<WidgetState> states,
  Widget? child,
) {
  if (!states.contains(WidgetState.hovered) ||
      states.contains(WidgetState.disabled)) {
    return child!;
  }
  return _highlight(context, child!, 20);
}

/// Grips and status symbols have no button state. Keep hover local to the
/// symbol so moving between them doesn't rebuild the map.
class MapIconHover extends StatefulWidget {
  const MapIconHover({super.key, required this.child, this.diameter = 20});
  final Widget child;
  final double diameter;

  @override
  State<MapIconHover> createState() => _MapIconHoverState();
}

class _MapIconHoverState extends State<MapIconHover> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: _hovered
          ? _highlight(context, widget.child, widget.diameter)
          : widget.child,
    );
  }
}
