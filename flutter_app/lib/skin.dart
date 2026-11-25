import 'package:flutter/material.dart';

import 'app_theme.dart';

const String skinKey = 'skin';

const List<String> appSkins = [
  'native',
  'synthwave',
  'cozy',
  'terminal',
  'disco',
  'zen',
];

class AppSkinStyle {
  const AppSkinStyle({
    required this.accent,
    required this.borderTint,
    required this.bgTint,
    required this.windowBg,
    required this.foreground,
    required this.borderWidth,
  });

  final Color accent;
  final Color borderTint;
  final Color bgTint;
  final Color windowBg;
  final Color foreground;
  final double borderWidth;

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

  Map<String, String> toDesktopColors() => {
    'accent': _hex(accent),
    'background': _hex(windowBg),
    'foreground': _hex(foreground),
  };
}

String normalizeSkin(String? raw) =>
    raw != null && appSkins.contains(raw) ? raw : 'native';

/// Visual accent palette for non-native skins; null for "native" so the
/// desktop theme stays untouched.
AppSkinStyle? skinStyle(String? skin) => switch (normalizeSkin(skin)) {
  'synthwave' => const AppSkinStyle(
    accent: Color(0xffff2e93),
    borderTint: Color(0xff00e5ff),
    bgTint: Color(0xff3a1259),
    windowBg: Color(0xff130924),
    foreground: Color(0xfff4eaff),
    borderWidth: 1.5,
  ),
  'cozy' => const AppSkinStyle(
    accent: Color(0xfff09a36),
    borderTint: Color(0xffe0822a),
    bgTint: Color(0xff593012),
    windowBg: Color(0xff21150e),
    foreground: Color(0xfff5e8d6),
    borderWidth: 1.25,
  ),
  'terminal' => const AppSkinStyle(
    accent: Color(0xff2ce868),
    borderTint: Color(0xff22c55e),
    bgTint: Color(0xff0d381a),
    windowBg: Color(0xff09130b),
    foreground: Color(0xffd2fce0),
    borderWidth: 1.25,
  ),
  'disco' => const AppSkinStyle(
    accent: Color(0xffd946ef),
    borderTint: Color(0xfffacc15),
    bgTint: Color(0xff4c1666),
    windowBg: Color(0xff1c0c2b),
    foreground: Color(0xfff8ecff),
    borderWidth: 1.5,
  ),
  'zen' => const AppSkinStyle(
    accent: Color(0xff52b798),
    borderTint: Color(0xff64c2a4),
    bgTint: Color(0xff1e3832),
    windowBg: Color(0xff141d1c),
    foreground: Color(0xffe2f0ec),
    borderWidth: 1.0,
  ),
  _ => null,
};

String skinLabel(String? skin) => switch (normalizeSkin(skin)) {
  'synthwave' => 'Synthwave',
  'cozy' => 'Cozy',
  'terminal' => 'Terminal',
  'disco' => 'Disco',
  'zen' => 'Zen',
  _ => 'Native',
};

/// Applies a non-native app skin onto [base]; returns [base] unchanged for
/// "native". Composes cleanly with [withWindowAlpha] applied afterwards.
ThemeData applySkinToTheme(ThemeData base, String? skin, {double? radius}) {
  final st = skinStyle(skin);
  if (st == null) return base;

  final r = radius ?? base.extension<Corners>()?.radius ?? 12.0;
  final sizes = Corners(r);
  final control = BorderRadius.circular(sizes.control);
  final small = BorderRadius.circular(sizes.small);
  final controlShape = RoundedRectangleBorder(borderRadius: control);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(r));
  final uiFont = base.textTheme.bodyMedium?.fontFamily;
  final appFonts = base.extension<AppFonts>() ?? const AppFonts();

  final cardFill = Color.alphaBlend(
    st.bgTint.withValues(alpha: 0.28),
    st.windowBg,
  );
  final surfaceMid = Color.alphaBlend(
    st.bgTint.withValues(alpha: 0.42),
    st.windowBg,
  );
  final surfaceHigh = Color.alphaBlend(
    st.bgTint.withValues(alpha: 0.56),
    st.windowBg,
  );
  final surfaceHighest = Color.lerp(
    Color.alphaBlend(st.bgTint.withValues(alpha: 0.62), st.windowBg),
    st.foreground,
    0.08,
  )!;
  final borderColor = st.borderTint.withValues(alpha: 0.48);

  final colors =
      ColorScheme.fromSeed(
        seedColor: st.accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: st.accent,
        onPrimary: st.accent.computeLuminance() > 0.4
            ? Colors.black
            : Colors.white,
        secondary: st.borderTint,
        onSecondary: st.borderTint.computeLuminance() > 0.4
            ? Colors.black
            : Colors.white,
        surface: st.windowBg,
        onSurface: st.foreground,
        onSurfaceVariant: Color.lerp(st.foreground, st.windowBg, 0.28)!,
        surfaceContainerLowest: Color.lerp(st.windowBg, st.bgTint, 0.16)!,
        surfaceContainerLow: cardFill,
        surfaceContainer: surfaceMid,
        surfaceContainerHigh: surfaceHigh,
        surfaceContainerHighest: surfaceHighest,
        outline: st.borderTint.withValues(alpha: 0.62),
        outlineVariant: st.borderTint.withValues(alpha: 0.42),
      );

  final extensions = [
    ...base.extensions.values.where(
      (ext) => ext is! Corners && ext is! AppFonts,
    ),
    sizes,
    appFonts,
  ];

  return ThemeData(
    colorScheme: colors,
    useMaterial3: true,
    fontFamily: uiFont,
    scaffoldBackgroundColor: st.windowBg,
    canvasColor: st.windowBg,
    extensions: extensions,
    cardTheme: CardThemeData(
      color: cardFill,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(r),
        side: BorderSide(color: borderColor, width: st.borderWidth),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: st.borderTint.withValues(alpha: 0.36),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surfaceContainerHigh,
      shape: shape,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surfaceContainer,
      shape: shape,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainer),
        shape: WidgetStatePropertyAll(shape),
      ),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainer),
        shape: WidgetStatePropertyAll(shape),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: control),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(r)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.surfaceContainerHigh,
      contentTextStyle: TextStyle(color: colors.onSurface, fontFamily: uiFont),
      actionTextColor: colors.primary,
      closeIconColor: colors.onSurfaceVariant,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: control,
        border: Border.all(color: colors.outlineVariant),
      ),
      textStyle: TextStyle(
        color: colors.onSurface,
        fontSize: 13,
        fontFamily: uiFont,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: controlShape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: controlShape),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: controlShape),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(shape: controlShape),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: controlShape),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(shape: controlShape),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Color.alphaBlend(
        st.bgTint.withValues(alpha: 0.32),
        st.windowBg,
      ),
      selectedColor: Color.alphaBlend(
        st.accent.withValues(alpha: 0.24),
        st.windowBg,
      ),
      side: BorderSide(color: borderColor, width: 1.0),
      shape: controlShape,
      labelStyle: TextStyle(color: st.foreground, fontFamily: uiFont),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: small),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(borderRadius: small),
    sliderTheme: SliderThemeData(
      trackShape: r <= 0
          ? const RectangularSliderTrackShape()
          : const RoundedRectSliderTrackShape(),
      thumbShape: KnobShape(square: r <= 0),
    ),
  );
}
