import 'package:maprisma/main.dart' show effectiveMapAnimate;
import 'package:maprisma/settings_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('hover colour accepts presets, the window theme and custom RGB', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(920, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    var layout = <String, dynamic>{};
    Widget view() => MaterialApp(
      home: Scaffold(
        body: SettingsView(
          section: 'map',
          settings: {
            'language': 'auto',
            'look': 'adwaita',
            'map_layers': const ['agents'],
            'flutter_map_layout': layout,
          },
          busy: false,
          tr: (key) => key,
          onBack: () {},
          onUpdate: (values) async {},
          onMapLayout: (change) => layout = change(layout),
        ),
      ),
    );
    await tester.pumpWidget(view());

    Finder option(String key) => find.byKey(ValueKey('map-hover-$key'));
    Future<void> tap(String key) async {
      await tester.ensureVisible(option(key));
      await tester.pumpAndSettle();
      await tester.tap(option(key));
      await tester.pumpWidget(view());
      await tester.pumpAndSettle();
    }

    await tester.scrollUntilVisible(
      option('theme'),
      200,
      scrollable: settingsList,
    );
    await tap('color-#ef5350');
    expect(layout['hover_color'], '#ef5350');
    await tap('theme');
    expect(layout['hover_color'], 'theme:window');
    expect(tester.widget<ChoiceChip>(option('theme')).selected, isTrue);
    expect(tester.widget<ChoiceChip>(option('theme')).showCheckmark, isFalse);
    expect(find.textContaining('window border colour'), findsOneWidget);
    await tap('custom');
    await tester.enterText(option('hex'), '#12');
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(layout['hover_color'], 'theme:window');
    await tap('custom');
    await tester.enterText(option('hex'), 'aB01F2');
    await tester.pump();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(view());
    expect(layout['hover_color'], '#ab01f2');
    await tap('icons');
    expect(option('theme'), findsNothing);
    await tap('icons');
    expect(find.text('#ab01f2'), findsOneWidget);
    await tap('color-#bdbdbd');
    expect(layout, {'hover_color': '#bdbdbd', 'hover_icons': true});
  });

  testWidgets('the border of the category cards: on, thickness, color', (
    tester,
  ) async {
    var layout = <String, dynamic>{};
    Widget view() => MaterialApp(
      home: Scaffold(
        body: SettingsView(
          section: 'all',
          settings: {
            'language': 'auto',
            'look': 'adwaita',
            'map_layers': const ['agents'],
            'flutter_map_layout': layout,
          },
          busy: false,
          tr: (key) => key,
          onBack: () {},
          onUpdate: (values) async {},
          onMapLayout: (change) => layout = change(layout),
        ),
      ),
    );
    await tester.pumpWidget(view());
    final toggle = find.byKey(const ValueKey('card-border'));
    await tester.scrollUntilVisible(toggle, 250, scrollable: settingsList);
    expect(find.byKey(const ValueKey('card-border-width-1')), findsNothing);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpWidget(view());
    expect(layout['card_border'], {'on': true});
    final red = find.byKey(const ValueKey('card-border-color-#ef5350'));
    await tester.ensureVisible(red);
    await tester.pumpAndSettle();
    await tester.tap(red);
    expect(layout['card_border'], {'on': true, 'color': '#ef5350'});
    final theme = find.byKey(const ValueKey('card-border-color-theme:primary'));
    await tester.ensureVisible(theme);
    await tester.pumpAndSettle();
    await tester.tap(theme);
    expect(layout['card_border'], {'on': true, 'color': 'theme:primary'});
    final line = find.byKey(const ValueKey('line-color-mcp-#66bb6a'));
    await tester.ensureVisible(line);
    await tester.pumpAndSettle();
    await tester.tap(line);
    expect(layout['line_colors'], {'mcp': '#66bb6a'});
    await tester.pumpWidget(view());
    final back = find.byKey(const ValueKey('line-color-mcp-default'));
    await tester.ensureVisible(back);
    await tester.pumpAndSettle();
    await tester.tap(back);
    expect(layout['line_colors'], <String, dynamic>{});
    // Show faded lines: on by default, off stores dim_lines: false.
    final faded = find.byKey(const ValueKey('map-faded-lines'));
    await tester.ensureVisible(faded);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(faded).value, isTrue);
    await tester.tap(faded);
    expect(layout['dim_lines'], isFalse);
    await tester.pumpWidget(view());
    expect(tester.widget<SwitchListTile>(faded).value, isFalse);

    // 3D map layout: on by default, off stores three_d: false, on again stores true.
    final map3d = find.byKey(const ValueKey('map-3d'));
    await tester.scrollUntilVisible(map3d, -250, scrollable: settingsList);
    await tester.ensureVisible(map3d);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(map3d).value, isTrue);
    await tester.tap(map3d);
    expect(layout['three_d'], isFalse);
    await tester.pumpWidget(view());
    expect(tester.widget<SwitchListTile>(map3d).value, isFalse);
    await tester.tap(map3d);
    expect(layout['three_d'], isTrue);

    await tester.pumpWidget(view());
    final cards = find.byKey(const ValueKey('map-3d-cards'));
    final groups = find.byKey(const ValueKey('map-3d-group-cards'));
    SwitchListTile tile(Finder f) => tester.widget<SwitchListTile>(f);
    Future<void> toggleMapOption(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpWidget(view());
    }

    expect(tile(cards).value, isTrue);
    expect(tile(groups).value, isTrue);
    expect(find.textContaining('without GPU acceleration'), findsOneWidget);
    await toggleMapOption(cards);
    expect(layout['three_d_cards'], isFalse);
    expect(tile(groups).value, isTrue);
    await toggleMapOption(map3d);
    expect(tile(cards).onChanged, isNull);
    expect(tile(groups).onChanged, isNull);
    final hover = find.byKey(const ValueKey('map-hover-icons'));
    expect(tile(hover).value, isTrue);
    await toggleMapOption(hover);
    expect(layout['hover_icons'], isFalse);
    expect(layout['three_d'], isFalse);
    await toggleMapOption(map3d);
    expect(tile(hover).value, isFalse);
    await toggleMapOption(hover);
    expect(layout['hover_icons'], isTrue);
    expect(tile(cards).value, isFalse);
    expect(tile(groups).value, isTrue);
    await toggleMapOption(groups);
    expect(layout['three_d_group_cards'], isFalse);
    expect(layout['three_d_cards'], isFalse);
    expect(layout['three_d'], isTrue);
    expect(layout['dim_lines'], isFalse);

    final wheel = find.byKey(const ValueKey('map-wheel-zoom'));
    await tester.scrollUntilVisible(wheel, -250, scrollable: settingsList);
    await tester.ensureVisible(wheel);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(wheel).value, isFalse);
    await tester.tap(wheel);
    await tester.pumpWidget(view());
    expect(tester.widget<SwitchListTile>(wheel).value, isTrue);
    expect(layout['three_d'], isTrue);
    await tester.tap(wheel);
    expect(layout['wheel_zoom'], isFalse);

    // A width changed elsewhere shows while Settings stays open.
    layout = {
      'card_border': {'on': true, 'width': 5},
    };
    await tester.pumpWidget(view());
    await tester.scrollUntilVisible(
      find.text('5 px'),
      -250,
      scrollable: settingsList,
    );
    expect(find.text('5 px'), findsOneWidget);
  });

  testWidgets('column widths: shown, kept with the layout, not lost on Back', (
    tester,
  ) async {
    var layout = <String, dynamic>{
      'pins': ['agent:a'],
      'column_widths': {'agents': 410},
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsView(
            section: 'all',
            settings: const {
              'language': 'auto',
              'look': 'adwaita',
              'map_layers': ['agents'],
              'flutter_map_layout': {
                'pins': ['agent:a'],
                'column_widths': {'agents': 410},
              },
            },
            busy: false,
            tr: (key) => key,
            onBack: () {},
            onUpdate: (values) async {},
            onMapLayout: (change) => layout = change(layout),
          ),
        ),
      ),
    );
    final current = find.byKey(const ValueKey('column_widths-agents'));
    final fallback = find.byKey(const ValueKey('column_defaults-agents'));
    await tester.scrollUntilVisible(fallback, 250, scrollable: settingsList);
    expect(
      find.descendant(of: current, matching: find.text('410')),
      findsOneWidget,
    );

    await tester.enterText(fallback, '5000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(layout['pins'], ['agent:a']);
    expect(layout['column_defaults'], {'agents': 900});

    await tester.enterText(current, '360');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    // Each field changes only its own value, so nothing goes back.
    expect(layout['column_widths'], {'agents': 360});
    expect(layout['column_defaults'], {'agents': 900});
  });

  testWidgets('manual mode and independent scan targets are editable', (
    tester,
  ) async {
    Map<String, dynamic>? updated;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsView(
            section: 'all',
            settings: const {
              'language': 'auto',
              'look': 'adwaita',
              'map_layers': ['agents'],
              'map_scan_interval': 0,
              'map_scan_targets': ['activity'],
            },
            busy: false,
            tr: (key) => key,
            onBack: () {},
            onUpdate: (values) async {
              updated = values;
            },
          ),
        ),
      ),
    );
    // Down to the last target this test uses: the list builds only what it shows.
    await tester.scrollUntilVisible(
      find.text('Agent details'),
      250,
      scrollable: settingsList,
    );
    final activity = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Activity and subagents'),
    );
    final agents = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, 'Agent details'),
    );
    expect(activity.value, isTrue);
    expect(agents.value, isFalse);
    agents.onChanged!(true);
    expect(updated, {
      'map_scan_targets': ['activity', 'agents'],
    });
    await tester.scrollUntilVisible(
      find.text('Pause scans while unfocused'),
      -200,
      scrollable: settingsList,
    );
    final pause = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Pause scans while unfocused'),
    );
    expect(pause.value, isFalse);
    pause.onChanged!(true);
    expect(updated, {'map_scan_pause_unfocused': true});
  });

  test(
    'effectiveMapAnimate keeps lights flowing unfocused when pause is off',
    () {
      expect(effectiveMapAnimate({}, focused: false), 'all');
      expect(
        effectiveMapAnimate({'map_scan_pause_unfocused': true}, focused: false),
        'off',
      );
      expect(
        effectiveMapAnimate({'map_scan_pause_unfocused': true}, focused: true),
        'all',
      );
      expect(
        effectiveMapAnimate({
          'map_animations': 'all',
          'map_scan_pause_unfocused': false,
        }, focused: false),
        'all',
      );
      expect(
        effectiveMapAnimate({
          'map_animations': 'agents',
          'map_scan_pause_unfocused': false,
        }, focused: false),
        'agents',
      );
      expect(
        effectiveMapAnimate({
          'map_animations': 'off',
          'map_scan_pause_unfocused': false,
        }, focused: true),
        'off',
      );
    },
  );
}

/// The page's own list in Settings (not the Find in Settings field).
Finder get settingsList => find
    .descendant(
      of: find.byKey(const ValueKey('settings-content')),
      matching: find.byType(Scrollable),
    )
    .first;
