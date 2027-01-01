import 'package:material_ui/material_ui.dart';

/// Scope hover feedback to map cards, including their injected action buttons.
/// Smart cards, connection handles and the rest of the app keep their own theme.
class MapCardLayer extends StatelessWidget {
  const MapCardLayer({
    super.key,
    required this.highlightIcons,
    required this.children,
  });
  final bool highlightIcons;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = IconButtonTheme.of(context);
    return IconButtonTheme(
      data: highlightIcons
          ? IconButtonThemeData(style: mapIconButtonStyle.merge(theme.style))
          : theme,
      child: _HoverPreference(
        enabled: highlightIcons,
        child: Stack(children: children),
      ),
    );
  }
}

class _HoverPreference extends InheritedWidget {
  const _HoverPreference({required this.enabled, required super.child});
  final bool enabled;

  @override
  bool updateShouldNotify(_HoverPreference oldWidget) =>
      enabled != oldWidget.enabled;
}

/// Use the icon's center, even when its button has asymmetric padding. The
/// circle is paint only and never changes the layout or the hit target.
Widget _highlight(BuildContext context, Widget icon, double diameter) => Stack(
  alignment: Alignment.center,
  fit: StackFit.passthrough,
  clipBehavior: Clip.none,
  children: [
    Positioned(
      width: diameter,
      height: diameter,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0x70000000)
                : const Color(0x24000000),
          ),
        ),
      ),
    ),
    icon,
  ],
);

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
    final enabled =
        context
            .dependOnInheritedWidgetOfExactType<_HoverPreference>()
            ?.enabled ??
        false;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: enabled && _hovered
          ? _highlight(context, widget.child, widget.diameter)
          : widget.child,
    );
  }
}
