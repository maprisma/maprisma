/// App Skins come from the kit (`package:maprisma_ui/skin.dart`); this file
/// keeps the app's `applySkinToTheme` with Maprisma's tweaks (kit README,
/// "App Skins").
library;

import 'package:material_ui/material_ui.dart';
import 'package:maprisma_ui/skin.dart';

import 'app_theme.dart';

export 'package:maprisma_ui/skin.dart';

/// Applies a non-native app skin onto [base]; returns [base] unchanged for
/// "native". Composes cleanly with `withWindowAlpha` applied afterwards.
ThemeData applySkinToTheme(ThemeData base, String? skin, {double? radius}) {
  final r = radius ?? base.extension<Corners>()?.radius ?? 12;
  return applySkin(
    base,
    skin,
    radius: r,
    tweaks: SkinTweaks(
      recipe: SkinRecipe.rebuild,
      extraExtensions: [
        Corners(r),
        base.extension<AppFonts>() ?? const AppFonts(),
      ],
      sliderThumbShape: KnobShape(square: r <= 0),
    ),
  );
}
