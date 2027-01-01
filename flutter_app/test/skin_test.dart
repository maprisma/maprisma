import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/app_theme.dart';
import 'package:maprisma/skin.dart';
import 'package:maprisma_ui/window_style.dart';

/// ThemeData properties as text (`#hash` ids cut): the slider's KnobShape is
/// a new object on every call.
Map<String, String> themeText(ThemeData t) => {
  for (final p
      in t.copyWith(extensions: const []).toDiagnosticsNode().getProperties())
    p.name!: '${p.value}'.replaceAll(RegExp(r'#[0-9a-f]{5}'), ''),
};

void main() {
  // Adapter tests: palette, ids and the rebuild recipe are the kit's
  // (maprisma_ui 0.7.0, tested there against this app's old skin.dart); here
  // only Maprisma's own choices are pinned: its tweaks and its extensions.
  test('normalizeSkin is the kit\'s lenient one', () {
    // Changed by design with kit 0.7.0: case and spaces are ignored now
    // (before: 'Synthwave' -> 'native').
    expect(normalizeSkin('Synthwave'), 'synthwave');
    expect(normalizeSkin(' zen '), 'zen');
    expect(normalizeSkin('unknown'), 'native');
  });

  test(
    'normalizeAppSkin and resolveAppSkin follow global skin when set to follow',
    () {
      expect(normalizeAppSkin(null), followSkin);
      expect(normalizeAppSkin(''), followSkin);
      expect(normalizeAppSkin('follow'), followSkin);
      expect(normalizeAppSkin('unknown'), 'native');
      expect(resolveAppSkin(null, globalSkin: 'cozy'), 'cozy');
      expect(resolveAppSkin('follow', globalSkin: 'synthwave'), 'synthwave');
      expect(resolveAppSkin('follow', globalSkin: 'follow'), 'native');
      expect(resolveAppSkin('native', globalSkin: 'cozy'), 'native');
      expect(resolveAppSkin('terminal', globalSkin: 'cozy'), 'terminal');
    },
  );

  test('applySkinToTheme is the kit applySkin with the rebuild recipe', () {
    final bases = {
      'light': appTheme(
        Brightness.light,
        mode: 'light',
        radius: 6,
        fonts: const {'ui': 'Inter', 'mono': 'JetBrains Mono'},
      ),
      'dark square': appTheme(Brightness.dark, radius: 0),
      // No Corners and no AppFonts: radius 12, empty AppFonts.
      'bare': ThemeData(useMaterial3: true),
    };
    for (final entry in bases.entries) {
      final base = entry.value;
      for (final radius in const <double?>[null, 0, 10]) {
        final r = radius ?? base.extension<Corners>()?.radius ?? 12;
        for (final id in appSkins.skip(1)) {
          final kit = applySkin(
            base,
            id,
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
          final app = applySkinToTheme(base, id, radius: radius);
          final reason = '${entry.key} $id r=$radius';
          expect(themeText(app), themeText(kit), reason: reason);
          expect(
            app.extensions.keys.toSet(),
            kit.extensions.keys.toSet(),
            reason: reason,
          );
          expect(app.extension<AppSkin>(), kit.extension<AppSkin>());
          expect(app.extension<Corners>()!.radius, r, reason: reason);
          expect(
            app.extension<AppFonts>()!.mono,
            base.extension<AppFonts>()?.mono,
            reason: reason,
          );
          expect(
            (app.sliderTheme.thumbShape! as KnobShape).square,
            r <= 0,
            reason: reason,
          );
        }
      }
    }
  });

  test(
    'applySkinToTheme leaves native untouched and styles non-native skins',
    () {
      final base = appTheme(
        Brightness.light,
        mode: 'light',
        radius: 6,
        fonts: const {'ui': 'Inter', 'mono': 'JetBrains Mono'},
      );
      expect(identical(applySkinToTheme(base, 'native'), base), isTrue);
      expect(identical(applySkinToTheme(base, null), base), isTrue);

      for (final id in appSkins.where((s) => s != 'native')) {
        final st = skinStyle(id)!;
        final themed = applySkinToTheme(base, id, radius: 6);
        expect(themed.brightness, Brightness.dark, reason: id);
        expect(themed.colorScheme.primary, st.accent, reason: id);
        expect(themed.colorScheme.surface, st.windowBg, reason: id);
        expect(themed.colorScheme.onSurface, st.foreground, reason: id);
        expect(themed.scaffoldBackgroundColor, st.windowBg, reason: id);
        expect(themed.extension<Corners>()?.radius, 6, reason: id);
        expect(
          themed.extension<AppFonts>()?.mono,
          'JetBrains Mono',
          reason: id,
        );
        final shape = themed.cardTheme.shape as RoundedRectangleBorder;
        expect(shape.borderRadius, BorderRadius.circular(6), reason: id);
        expect(shape.side.width, st.borderWidth, reason: id);
        expect(
          themed.cardTheme.color,
          Color.alphaBlend(st.bgTint.withValues(alpha: 0.28), st.windowBg),
          reason: id,
        );
      }
    },
  );

  test('applySkinToTheme composes cleanly with withWindowAlpha', () {
    final base = appTheme(Brightness.dark, radius: 12);
    final skinned = applySkinToTheme(base, 'synthwave', radius: 12);
    final glassy = withWindowAlpha(skinned, glassyAlpha);

    expect(glassy.scaffoldBackgroundColor.a, closeTo(glassyAlpha, 0.01));
    expect(glassy.canvasColor.a, closeTo(glassyAlpha, 0.01));
    expect(glassy.cardTheme.color!.a, closeTo((1 + glassyAlpha) / 2, 0.01));
    expect(glassy.dialogTheme.backgroundColor!.a, closeTo(1.0, 0.01));
    expect(glassy.popupMenuTheme.color!.a, closeTo(1.0, 0.01));
    final shape = glassy.cardTheme.shape as RoundedRectangleBorder;
    expect(shape.side.width, 1.5);
  });
}
