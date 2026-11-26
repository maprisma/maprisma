import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/app_theme.dart';
import 'package:maprisma/skin.dart';
import 'package:maprisma_ui/window_style.dart';

void main() {
  test('appSkins order and normalization', () {
    expect(appSkins, [
      'native',
      'synthwave',
      'cozy',
      'terminal',
      'disco',
      'zen',
    ]);
    for (final id in appSkins) {
      expect(normalizeSkin(id), id);
    }
    expect(normalizeSkin(null), 'native');
    expect(normalizeSkin(''), 'native');
    expect(normalizeSkin('unknown'), 'native');
    expect(normalizeSkin('Synthwave'), 'native');
  });

  test(
    'skinStyle returns exact palettes for non-native skins and null for native',
    () {
      expect(skinStyle('native'), isNull);
      expect(skinStyle(null), isNull);
      expect(skinStyle('bogus'), isNull);

      final synth = skinStyle('synthwave')!;
      expect(synth.accent, const Color(0xffff2e93));
      expect(synth.borderTint, const Color(0xff00e5ff));
      expect(synth.bgTint, const Color(0xff3a1259));
      expect(synth.windowBg, const Color(0xff130924));
      expect(synth.foreground, const Color(0xfff4eaff));
      expect(synth.borderWidth, 1.5);
      expect(synth.toDesktopColors(), {
        'accent': '#ff2e93',
        'background': '#130924',
        'foreground': '#f4eaff',
      });

      final cozy = skinStyle('cozy')!;
      expect(cozy.accent, const Color(0xfff09a36));
      expect(cozy.borderTint, const Color(0xffe0822a));
      expect(cozy.bgTint, const Color(0xff593012));
      expect(cozy.windowBg, const Color(0xff21150e));
      expect(cozy.foreground, const Color(0xfff5e8d6));
      expect(cozy.borderWidth, 1.25);

      final terminal = skinStyle('terminal')!;
      expect(terminal.accent, const Color(0xff2ce868));
      expect(terminal.borderTint, const Color(0xff22c55e));
      expect(terminal.bgTint, const Color(0xff0d381a));
      expect(terminal.windowBg, const Color(0xff09130b));
      expect(terminal.foreground, const Color(0xffd2fce0));
      expect(terminal.borderWidth, 1.25);

      final disco = skinStyle('disco')!;
      expect(disco.accent, const Color(0xffd946ef));
      expect(disco.borderTint, const Color(0xfffacc15));
      expect(disco.bgTint, const Color(0xff4c1666));
      expect(disco.windowBg, const Color(0xff1c0c2b));
      expect(disco.foreground, const Color(0xfff8ecff));
      expect(disco.borderWidth, 1.5);

      final zen = skinStyle('zen')!;
      expect(zen.accent, const Color(0xff52b798));
      expect(zen.borderTint, const Color(0xff64c2a4));
      expect(zen.bgTint, const Color(0xff1e3832));
      expect(zen.windowBg, const Color(0xff141d1c));
      expect(zen.foreground, const Color(0xffe2f0ec));
      expect(zen.borderWidth, 1.0);
    },
  );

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
