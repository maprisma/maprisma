import 'dart:convert';
import 'dart:io' show Platform;
import 'folder_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:maprisma_ui/settings.dart';
import 'package:maprisma_ui/update.dart';
import 'app_look.dart';
import 'core_client.g.dart';
import 'dictation_card.dart';
import 'topic_summaries_switch.dart';
import 'window_popup.dart';
import 'app_theme.dart';
import 'skin.dart';
import 'map_3d.dart';
import 'map_icon_hover.dart'
    show defaultHoverColor, windowHoverColor, mapHoverColor;
import 'map_layout.dart'
    show
        mapColor,
        mapColumnKeys,
        mapThemeColors,
        mapColumnMaxWidth,
        mapColumnMinWidth;
import 'map_smart_card.dart' show mapSmartColumns;

class SettingsView extends StatelessWidget {
  const SettingsView({
    super.key,
    required this.settings,
    required this.busy,
    required this.tr,
    required this.onUpdate,
    this.onRules,
    this.onOpenReports,
    this.askHelpers = const [],
    this.askHelper,
    this.checkingAskHelpers = false,
    this.askHelpersFailed = false,
    this.onOpenAskAi,
    this.onSetUpLocal,
    this.onRetryHelper,
    this.onMapLayout,
    required this.onBack,
    this.desktopTheme = const {},
    this.checkers = const [],
    this.helpers,
    this.mcpChecks,
    this.mcpChecking = false,
    this.onCheckMcp,
    this.changes,
    this.windowRounding,
    this.popupAvailable = true,
    this.onUndoChange,
    this.unitName = '',
    this.client,
    this.dictation,
    this.section,
    this.updater,
    this.language,
  });

  /// The section to open at ('general', 'map', …); 'all' shows every group
  /// at once. Null: the one chosen last.
  final String? section;
  final Updater? updater;
  final String? language;

  final Map<String, dynamic> settings;

  /// The map keeps its layout itself. A change gets the latest layout and
  /// returns the new one, so two changes never undo each other.
  final void Function(
    Map<String, dynamic> Function(Map<String, dynamic> layout) change,
  )?
  onMapLayout;
  final Map desktopTheme;
  final bool busy;
  final String Function(String) tr;
  final Future<void> Function(Map<String, dynamic>) onUpdate;

  /// Opens the window with the rules of what may be done.
  final VoidCallback? onRules;
  final VoidCallback? onOpenReports;
  final List<Map<String, dynamic>> askHelpers;
  final String? askHelper;
  final bool checkingAskHelpers, askHelpersFailed;
  final VoidCallback? onOpenAskAi, onSetUpLocal, onRetryHelper;
  final VoidCallback onBack;

  /// The installed agents that can do the checks (command, name).
  final List<Map> checkers;

  /// helper.snapshot: the local helper's candidates, suggestion and choice.
  final Map<String, dynamic>? helpers;

  /// Settings › Daily AI checks: the last check's summary (checks.mcp_*),
  /// whether one runs, and Check now.
  final Map<String, dynamic>? mcpChecks;
  final bool mcpChecking;
  final VoidCallback? onCheckMcp;

  /// Recent changes (changes.history): the connection changes kept on disk,
  /// each with Undo, also after a restart; null while loading.
  final List<Map<String, dynamic>>? changes;

  /// Hyprland's window rounding, for Corners "Like windows" (null: unknown).
  final int? windowRounding;

  /// Whether this desktop has the popup under the bar (Omarchy only); else
  /// the choice is shown disabled with the reason.
  final bool popupAvailable;
  final ValueChanged<String>? onUndoChange;

  /// The provider watcher's user service, as the user sees it in systemctl.
  final String unitName;
  final CoreClient? client;
  final Map<String, dynamic>? dictation;

  /// What the cards say, recorded while they are built: Find in Settings
  /// searches it (the translated texts, in the order the cards come).
  static List<Object>? _log;
  String _t(String text) {
    final shown = tr(text);
    _log?.add(shown);
    return shown;
  }

  static const _boxItems = [
    (
      'rate',
      'Tokens per second',
      'How fast its latest reply came: output tokens over the time from its input to the end.',
    ),
    ('context', 'Context size', 'How many tokens its model can keep in mind.'),
    (
      'used',
      'Context used',
      'The part of the context in use: green, yellow from 75 %, red over 90 %, as the batteries.',
    ),
  ];
  static const _boxSizes = [7, 8, 9, 10, 12];

  /// Settings › Usage statistics box: whether a working agent shows it,
  /// what it shows, and how big.
  /// Each map column: the width now and the default a double click returns
  /// to; both empty mean the automatic width.
  List<Widget> _columnWidthRows() {
    final layout = settings['flutter_map_layout'] as Map? ?? const {};
    void change(String list, String column, int? width) {
      onMapLayout?.call((latest) {
        final widths = {...(latest[list] as Map? ?? const {})};
        if (width == null) {
          widths.remove(column);
        } else {
          widths[column] = width;
        }
        return {...latest, list: widths};
      });
    }

    return [
      const SizedBox(height: 8),
      Text(_t('Column widths')),
      for (var i = 0; i < mapColumnKeys.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
          // Narrow: the two fields go under the column's name.
          child: LayoutBuilder(
            builder: (context, box) {
              final fields = [
                for (final (list, label) in const [
                  ('column_widths', 'Current width'),
                  ('column_defaults', 'Default width'),
                ])
                  SizedBox(
                    width: 150,
                    child: _WidthField(
                      key: ValueKey('$list-${mapColumnKeys[i]}'),
                      label: _t(label),
                      hint: _t('Automatic'),
                      value: (layout[list] as Map?)?[mapColumnKeys[i]] as num?,
                      enabled: !busy,
                      onChanged: (width) =>
                          change(list, mapColumnKeys[i], width),
                    ),
                  ),
              ];
              final name = Text(_t(mapSmartColumns[i].$2));
              if (box.maxWidth < 480) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    name,
                    const SizedBox(height: AppSpace.xs),
                    Wrap(
                      spacing: AppSpace.md,
                      runSpacing: AppSpace.sm,
                      children: fields,
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: name),
                  for (final field in fields) ...[
                    const SizedBox(width: AppSpace.md),
                    field,
                  ],
                ],
              );
            },
          ),
        ),
    ];
  }

  List<Widget> _hoverColorRows(BuildContext context, String chosen) {
    final colors = Theme.of(context).colorScheme;
    final disabled = busy || onMapLayout == null;
    const swatches = [defaultHoverColor, '#212121', ..._borderColors];
    final custom = chosen != windowHoverColor && !swatches.contains(chosen);
    void pick(String value) =>
        onMapLayout?.call((latest) => {...latest, 'hover_color': value});
    Widget sample(String value) => Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: mapHoverColor(value, colors),
        border: Border.all(color: colors.onSurface),
      ),
    );
    return [
      Text(_t('Hover circle colour')),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceChip(
            key: const ValueKey('map-hover-theme'),
            avatar: sample(windowHoverColor),
            showCheckmark: false,
            label: Text(_t('Theme related')),
            tooltip: _t(
              'Uses the window border colour and follows theme changes.',
            ),
            selected: chosen == windowHoverColor,
            onSelected: disabled ? null : (_) => pick(windowHoverColor),
          ),
          ActionChip(
            key: const ValueKey('map-hover-custom'),
            avatar: custom
                ? sample(chosen)
                : const Icon(Icons.colorize, size: 18),
            label: Text(custom ? chosen : _t('Custom colour')),
            onPressed: disabled
                ? null
                : () async {
                    final initial =
                        mapHoverColor(chosen, colors).toARGB32() & 0xffffff;
                    var value = '#${initial.toRadixString(16).padLeft(6, '0')}';
                    final result = await showDialog<String>(
                      context: context,
                      builder: (context) => StatefulBuilder(
                        builder: (context, update) {
                          final valid = RegExp(
                            r'^#[a-f0-9]{6}$',
                          ).hasMatch(value);
                          return AlertDialog(
                            title: Text(_t('Hover circle colour')),
                            content: TextFormField(
                              key: const ValueKey('map-hover-hex'),
                              initialValue: value,
                              autofocus: true,
                              decoration: InputDecoration(
                                labelText: '#RRGGBB',
                                suffixIcon: valid
                                    ? Center(
                                        widthFactor: 1,
                                        child: sample(value),
                                      )
                                    : null,
                              ),
                              onChanged: (text) => update(() {
                                value = text.trim().toLowerCase();
                                if (!value.startsWith('#')) value = '#$value';
                              }),
                              onFieldSubmitted: (_) {
                                if (valid) Navigator.pop(context, value);
                              },
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: Text(_t('Cancel')),
                              ),
                              FilledButton(
                                onPressed: valid
                                    ? () => Navigator.pop(context, value)
                                    : null,
                                child: Text(_t('Apply')),
                              ),
                            ],
                          );
                        },
                      ),
                    );
                    if (result != null && context.mounted) pick(result);
                  },
          ),
        ],
      ),
      if (chosen == windowHoverColor)
        Text(
          _t('Uses the window border colour and follows theme changes.'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: _colorChoices(
          context,
          'map-hover-color',
          chosen,
          disabled ? null : pick,
          values: swatches,
        ),
      ),
    ];
  }

  /// The border around the map's category cards.
  List<Widget> _cardBorderRows(BuildContext context) {
    final layout = settings['flutter_map_layout'] as Map? ?? const {};
    final border = layout['card_border'] as Map? ?? const {};
    final on = border['on'] == true;
    void change(Map<String, dynamic> Function(Map old) edit) {
      onMapLayout?.call(
        (latest) => {
          ...latest,
          'card_border': edit(latest['card_border'] as Map? ?? const {}),
        },
      );
    }

    return [
      SwitchListTile(
        key: const ValueKey('card-border'),
        contentPadding: EdgeInsets.zero,
        title: Text(_t('Borders around category cards')),
        value: on,
        onChanged: busy
            ? null
            : (value) => change((old) => {...old, 'on': value}),
      ),
      if (on) ...[
        DropdownButtonFormField<int>(
          key: ValueKey('card-border-width-${border['width'] ?? 1}'),
          initialValue: border['width'] as int? ?? 1,
          decoration: InputDecoration(labelText: _t('Border thickness')),
          items: [
            for (var w = 1; w <= 8; w++)
              DropdownMenuItem(value: w, child: Text('$w px')),
          ],
          onChanged: busy
              ? null
              : (value) => change((old) => {...old, 'width': value}),
        ),
        const SizedBox(height: 12),
        Text(_t('Border colour')),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const ValueKey('card-border-color-theme'),
              label: Text(_t('Theme')),
              selected: border['color'] == null,
              onSelected: busy
                  ? null
                  : (_) => change((old) => {...old}..remove('color')),
            ),
            ..._colorChoices(
              context,
              'card-border-color',
              border['color'] as String?,
              (value) => change((old) => {...old, 'color': value}),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    ];
  }

  /// The theme's colours first, then fixed ones; each a round swatch.
  List<Widget> _colorChoices(
    BuildContext context,
    String key,
    String? chosen,
    ValueChanged<String>? pick, {
    List<String>? values,
  }) {
    final colors = Theme.of(context).colorScheme;
    String label(String value) => value == defaultHoverColor
        ? _t('Light grey')
        : value.startsWith('theme:')
        ? _t(_themeNames[value.substring(6)]!)
        : value;
    return [
      for (final value
          in values ??
              [for (final t in mapThemeColors) 'theme:$t', ..._borderColors])
        Tooltip(
          message: label(value),
          child: Semantics(
            button: true,
            selected: chosen == value,
            label: label(value),
            child: InkWell(
              key: ValueKey('$key-$value'),
              customBorder: const CircleBorder(),
              onTap: busy || pick == null ? null : () => pick(value),
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: mapColor(value, colors),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: colors.onSurface,
                    width: chosen == value ? 3 : 1,
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
  }

  /// Settings › Map: a colour per kind of line, or the theme's.
  List<Widget> _lineColorRows(BuildContext context) {
    final layout = settings['flutter_map_layout'] as Map? ?? const {};
    final chosen = layout['line_colors'] as Map? ?? const {};
    void change(String kind, String? value) => onMapLayout?.call((latest) {
      final colors = {...(latest['line_colors'] as Map? ?? const {})};
      value == null ? colors.remove(kind) : colors[kind] = value;
      return {...latest, 'line_colors': colors};
    });
    return [
      SwitchListTile(
        key: const ValueKey('map-faded-lines'),
        contentPadding: EdgeInsets.zero,
        title: Text(_t('Show faded lines')),
        subtitle: Text(
          _t(
            "While a box is selected, the lines of other boxes stay visible, faded. Off: only the selected box's lines are drawn.",
          ),
        ),
        value: layout['dim_lines'] != false,
        onChanged: busy || onMapLayout == null
            ? null
            : (on) => onMapLayout!((latest) => {...latest, 'dim_lines': on}),
      ),
      const SizedBox(height: 12),
      Text(_t('Line colours')),
      for (final line in _lineKinds.entries) ...[
        const SizedBox(height: 8),
        Text(_t(line.value), style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: ValueKey('line-color-${line.key}-default'),
              label: Text(_t('Theme')),
              selected: chosen[line.key] == null,
              onSelected: busy ? null : (_) => change(line.key, null),
            ),
            ..._colorChoices(
              context,
              'line-color-${line.key}',
              chosen[line.key] as String?,
              (value) => change(line.key, value),
            ),
          ],
        ),
      ],
      const SizedBox(height: 12),
    ];
  }

  List<Widget> _usageBoxRows(bool dense) {
    final on = settings['usage_box'] as bool? ?? true;
    final items = [
      for (final i
          in settings['usage_box_items'] as List? ??
              const ['rate', 'context', 'used'])
        '$i',
    ];
    return [
      SwitchListTile(
        key: const ValueKey('usage-box'),
        title: Text(_t('Show the usage statistics box')),
        subtitle: Text(
          _t(
            "Small numbers over a working agent's line to its provider, while light runs along it, read from the agent's own session files (numbers only).",
          ),
        ),
        value: on,
        onChanged: busy ? null : (value) => onUpdate({'usage_box': value}),
      ),
      for (final (item, title, hint) in _boxItems)
        SwitchListTile(
          key: ValueKey('usage-box-$item'),
          title: Text(_t(title)),
          subtitle: Text(_t(hint)),
          value: items.contains(item),
          onChanged: busy || !on
              ? null
              : (value) => onUpdate({
                  'usage_box_items': [
                    for (final (i, _, _) in _boxItems)
                      if (i == item ? value : items.contains(i)) i,
                  ],
                }),
        ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<int>(
          key: ValueKey('usage-box-size-${settings['usage_box_size']}'),
          isDense: dense,
          isExpanded: true,
          itemHeight: null,
          initialValue: _boxSizes.contains(settings['usage_box_size'])
              ? settings['usage_box_size'] as int
              : 7,
          decoration: InputDecoration(
            labelText: _t('Text size'),
            helperText: _t('How big its numbers are written on the line.'),
          ),
          items: [
            for (final n in _boxSizes)
              DropdownMenuItem(
                value: n,
                child: Text(
                  _t(
                    n == 7 ? '{0} pt (default)' : '{0} pt',
                  ).replaceAll('{0}', '$n'),
                ),
              ),
          ],
          onChanged: busy || !on
              ? null
              : (v) => v == null ? null : onUpdate({'usage_box_size': v}),
        ),
      ),
    ];
  }

  /// Settings › Local helper: Off, or an agent with a model of the local
  /// LLM (the suggestion marked; choosing one confirms it).
  static String _when(BuildContext context, DateTime t) {
    final words = MaterialLocalizations.of(context);
    return '${words.formatShortDate(t)} '
        '${words.formatTimeOfDay(TimeOfDay.fromDateTime(t))}';
  }

  /// The app's keyboard shortcuts, grouped, each with what it does
  /// (Settings › Shortcuts; Find in Settings finds them).
  static const _shortcuts = [
    (
      'Window',
      [
        ('Ctrl+1', 'Projects tab'),
        ('Ctrl+2', 'AI Map tab'),
        ('Ctrl+,', 'Open Settings'),
        ('F1', 'Open Help'),
        ('F5', 'Read the setup again (Refresh)'),
        (
          'F12',
          'Save a picture of this window (it can be turned off under General)',
        ),
        ('Esc', 'Leave a page or close a dialog'),
        ('Backspace', 'Back a page, when no text field has the keyboard'),
      ],
    ),
    (
      'AI Map',
      [
        ('Ctrl++', 'Zoom in'),
        ('Ctrl+−', 'Zoom out'),
        ('Ctrl+0', 'Fit the map to the window'),
        ('Tab', 'The next box or button'),
        ('Enter', 'Open the box that has the keyboard'),
        (
          'Ctrl+↑ / Ctrl+↓',
          'Move the box or card that has the keyboard one place up or down; it stays in its card or column',
        ),
      ],
    ),
    (
      'Projects',
      [
        ('Ctrl+↑ / Ctrl+↓', 'Move the card that has the keyboard one place'),
        ('Ctrl+Home / Ctrl+End', 'Move it to the top or the end of the board'),
      ],
    ),
    (
      'Ask AI',
      [
        ('Enter', 'Send the question'),
        ('Ctrl+Enter', 'A new line in the question'),
      ],
    ),
    (
      'Terminal',
      [
        ('Ctrl+Shift+C', 'Copy the selection'),
        ('Ctrl+A', 'Select all'),
        ('Ctrl+V / Ctrl+Shift+V', 'Paste'),
      ],
    ),
  ];

  List<Widget> _shortcutRows(BuildContext context) {
    final theme = Theme.of(context);
    return [
      _Heading('shortcuts', _t('Keyboard shortcuts')),
      const SizedBox(height: 8),
      Text(
        _t(
          'The keys that work inside the app. Shortcuts that start the app or open it from the desktop are set in your desktop.',
        ),
      ),
      for (final (group, keys) in _shortcuts) ...[
        const SizedBox(height: AppSpace.md),
        Text(_t(group), style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        for (final (combo, what) in keys)
          Padding(
            key: ValueKey('shortcut-$group-$combo'),
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 180,
                  child: Text(
                    _t(combo),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(child: Text(_t(what))),
              ],
            ),
          ),
      ],
      const SizedBox(height: AppSpace.md),
    ];
  }

  List<Widget> _changeRows(BuildContext context) {
    final changes = this.changes;
    if (changes == null) return const [];
    return [
      _Heading('changes', _t('Recent changes')),
      const SizedBox(height: 8),
      Text(
        _t(
          "Every change this app wrote to an agent's settings, newest first. Undo puts back what was not changed again since, also after the app was closed or crashed.",
        ),
      ),
      if (changes.isEmpty) Text(_t('No changes yet.')),
      for (final c in changes)
        ListTile(
          key: ValueKey('change-${c['id']}'),
          contentPadding: EdgeInsets.zero,
          title: Text(_when(context, DateTime.parse('${c['when']}'))),
          subtitle: Text(
            [
              ...(c['changed'] as List).take(3),
              if ((c['count'] as int? ?? 0) > 3) '…',
            ].join(', '),
          ),
          trailing: (c['undoable'] as List).isEmpty
              ? Tooltip(
                  message: _t('Changed again since: nothing left to undo'),
                  child: const Icon(Icons.history_toggle_off),
                )
              : OutlinedButton(
                  key: ValueKey('undo-${c['id']}'),
                  onPressed: busy || onUndoChange == null
                      ? null
                      : () => onUndoChange!(c['id'] as String),
                  child: Text(_t('Undo')),
                ),
        ),
    ];
  }

  /// A read-only summary. Ask AI and Reports keep their own selectors and
  /// consent checks. Opening Settings never sends a question.
  List<Widget> _helperOverview() {
    final active = askHelper == null
        ? askHelpers.firstOrNull
        : askHelpers.where((h) => h['command'] == askHelper).firstOrNull;
    final checker =
        checkers
            .where((c) => c['command'] == settings['ai_checks_agent'])
            .firstOrNull ??
        checkers.firstOrNull;
    final local = active?['local'] == true;
    final missing = askHelper != null && active == null;
    final name = active?['name'] ?? active?['command'] ?? askHelper;
    final destination = checkingAskHelpers
        ? _t('Checking…')
        : askHelpersFailed || missing
        ? [?name, _t('Unavailable')].join(' · ')
        : active == null
        ? _t('No AI helper is set up yet.')
        : [
            if (askHelper == null) _t('Default'),
            name,
            _t(local ? 'Local server' : 'Online · uses plan/tokens'),
          ].join(' · ');
    final daily = settings['ai_checks'] != true
        ? _t('Off')
        : checker == null
        ? _t('Unavailable')
        : "${_t('On')} · ${checker['name']}";

    Widget summary(String title, String detail, [Widget? action]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, size) {
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 3),
              Text(detail),
            ],
          );
          if (action == null) return content;
          if (size.maxWidth < MediaQuery.textScalerOf(context).scale(440)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [content, action],
            );
          }
          return Row(
            children: [
              Expanded(child: content),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: size.maxWidth * 0.4),
                child: action,
              ),
            ],
          );
        },
      ),
    );

    Widget? ifAvailable(VoidCallback? action, String label) => action == null
        ? null
        : TextButton(onPressed: busy ? null : action, child: Text(label));

    final configure = _t('Configure');
    final dictationLabel = _t('Dictation settings');
    return [
      summary(
        _t('Ask AI'),
        [
          destination,
          if (local && !checkingAskHelpers && !askHelpersFailed)
            _t('This server may forward requests.'),
        ].join('\n'),
        ifAvailable(
          onOpenAskAi,
          _t(
            missing
                ? 'Choose another helper'
                : active == null
                ? 'Choose a helper'
                : 'Change',
          ),
        ),
      ),
      if (onRetryHelper != null)
        Text(_t('Check which helpers are installed. No question is sent.')),
      if (onRetryHelper != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('helper-check'),
            onPressed: busy || checkingAskHelpers ? null : onRetryHelper,
            icon: const Icon(Icons.refresh),
            label: Text(
              _t(askHelpersFailed || missing ? 'Retry' : 'Check availability'),
            ),
          ),
        ),
      const Divider(),
      summary(
        _t('Reports'),
        _t('Choose a helper when creating a report.'),
        ifAvailable(onOpenReports, _t('Open Reports')),
      ),
      summary(
        _t('Daily AI checks'),
        daily,
        Builder(
          builder: (context) => TextButton(
            key: const ValueKey('helper-configure'),
            onPressed: busy
                ? null
                : () => context
                      .findAncestorStateOfType<_SettingsPagesState>()!
                      ._configureHelper(),
            child: Text(configure),
          ),
        ),
      ),
      summary(_t('Project teams'), _t('Choose the agents in each project.')),
      const Divider(),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (onSetUpLocal != null)
            OutlinedButton(
              onPressed: busy ? null : onSetUpLocal,
              child: Text(_t('Set up a local model')),
            ),
          if (onRules != null)
            OutlinedButton(
              onPressed: busy ? null : onRules,
              child: Text(_t('Review permissions')),
            ),
          Builder(
            builder: (context) => OutlinedButton(
              onPressed: busy
                  ? null
                  : () => context
                        .findAncestorStateOfType<_SettingsPagesState>()!
                        ._choose('dictation'),
              child: Text(dictationLabel),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _helperRows() {
    final found = (helpers?['candidates'] as List? ?? const []).cast<Map>();
    final suggested = helpers?['suggested'] as Map?;
    String keyOf(dynamic k) => k is Map ? jsonEncode(k) : '';
    final current = keyOf(helpers?['chosen']);
    return [
      DropdownButtonFormField<String>(
        key: ValueKey('local-helper-$current-${found.length}'),
        initialValue: current,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: _t('Local helper'),
          helperText: _t(
            'A model of a model server on this computer (llama.cpp, Ollama, LM Studio and others, on port 8080, 11434 or 1234) answers the AI help that needs no web (which MCP server fits, help with local LLMs, reports). Maprisma asks the server itself and starts no agent for it. It sends only to 127.0.0.1 on that port, and only when the program answering there runs under your own account. The server may pass a question on to other services (for example a cloud model), and Maprisma cannot check this. Suggested: the largest chat model your graphics card holds.',
          ),
          helperMaxLines: 6,
        ),
        items: [
          DropdownMenuItem(
            value: '',
            child: Text(_t(found.isEmpty ? 'None set up' : 'Off')),
          ),
          for (final c in found)
            DropdownMenuItem(
              value: keyOf(c['key']),
              child: Text(
                '${c['label']}${keyOf(c['key']) == keyOf(suggested?['key']) ? ' ${_t('(suggested)')}' : ''}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: busy || found.isEmpty
            ? null
            : (v) => onUpdate({
                'ai_local_helper': v == null || v.isEmpty
                    ? <String, dynamic>{}
                    : jsonDecode(v) as Map<String, dynamic>,
              }),
      ),
    ];
  }

  static const _limits = [10, 25, 50, 100, 200, 500];
  static const _yellows = [50, 60, 70, 75, 80, 85];
  static const _reds = [80, 85, 90, 95, 100];

  /// Settings › Costs: the currency, a day's limit for an agent paid per
  /// token, and the yellow and red levels (red always above yellow: the
  /// other one moves along, as the reference does).
  List<Widget> _costRows(bool dense) {
    final yellow = settings['warn_yellow'] as int? ?? 75;
    final red = settings['warn_red'] as int? ?? 90;
    String used(int n, int standard) => _t(
      n == standard ? '{0} % used (default)' : '{0} % used',
    ).replaceAll('{0}', '$n');
    Widget choice<T>(
      String key,
      String label,
      String hint,
      T value,
      List<(T, String)> items,
      ValueChanged<T> onChanged,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<T>(
        key: ValueKey('$key-$value'),
        isDense: dense,
        isExpanded: true,
        itemHeight: null,
        initialValue: value,
        decoration: InputDecoration(
          labelText: _t(label),
          helperText: _t(hint),
          helperMaxLines: 3,
        ),
        items: [
          for (final (v, text) in items)
            DropdownMenuItem(value: v, child: Text(text)),
        ],
        onChanged: busy ? null : (v) => v == null ? null : onChanged(v),
      ),
    );
    return [
      choice<String>(
        'cost-currency',
        'Currency',
        "What an agent paid per token cost is shown in. Euros use the European Central Bank's daily reference rate, fetched once a day from ecb.europa.eu.",
        settings['cost_currency'] == 'eur' ? 'eur' : 'usd',
        [('usd', _t(r'US dollar ($)')), ('eur', _t('Euro (€)'))],
        (v) => onUpdate({'cost_currency': v}),
      ),
      choice<int>(
        'cost-limit',
        "A day's limit",
        'For an agent paid per token: its cost label turns yellow and red at the levels below. In the currency above.',
        settings['cost_limit'] as int? ?? 100,
        [
          for (final n in _limits)
            (
              n,
              _t(
                n == 100 ? '{0} a day (default)' : '{0} a day',
              ).replaceAll('{0}', '$n'),
            ),
        ],
        (v) => onUpdate({'cost_limit': v}),
      ),
      choice<int>(
        'warn-yellow',
        'Yellow from',
        "An agent paid per token turns yellow from this share of a day's limit; an agent on a subscription from this share of its plan's limit used (its battery).",
        yellow,
        [for (final n in _yellows) (n, used(n, 75))],
        (v) => onUpdate({
          'warn_yellow': v,
          'warn_red': red > v ? red : _reds.firstWhere((n) => n > v),
        }),
      ),
      choice<int>(
        'warn-red',
        'Red from',
        'Red from this share, for both kinds. Always above yellow.',
        red,
        [for (final n in _reds) (n, used(n, 90))],
        (v) => onUpdate({
          'warn_red': v,
          'warn_yellow': yellow < v ? yellow : _yellows.lastWhere((n) => n < v),
        }),
      ),
    ];
  }

  /// Drop-downs stay dense (as tall as a text field) in the wide layout at normal text; the
  /// compact layout (as _SettingsPages decides it: narrower than 840 px times the text scale)
  /// or larger text lets a long value wrap onto more lines.
  static bool denseFields(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return scale <= 1 && MediaQuery.sizeOf(context).width >= 840;
  }

  @override
  Widget build(BuildContext context) {
    final dense = denseFields(context);
    const languages = {
      'auto': 'System',
      'en': 'English',
      'de': 'Deutsch',
      'es': 'Español',
      'fr': 'Français',
      'it': 'Italiano',
      'nl': 'Nederlands',
      'pl': 'Polski',
      'pt': 'Português',
    };
    const layers = {
      'agents': 'Agents',
      'online': 'Online',
      'local': 'Local',
      'models': 'Models',
      'mcp': 'MCP servers',
      'skills': 'Skills',
    };
    final enabled = (settings['map_layers'] as List).cast<String>();
    final mapLayout = settings['flutter_map_layout'] as Map?;
    final threeD = map3dEnabled(mapLayout);
    _log = [];
    final List<Widget> items;
    final List<Object> log;
    try {
      items = <Widget>[
        _Heading('general', _t('Language')),
        DropdownButtonFormField<String>(
          key: ValueKey('language-${settings['language']}'),
          isDense: dense,
          isExpanded: true,
          itemHeight: null,
          initialValue: languages.containsKey(settings['language'])
              ? settings['language'] as String
              : 'auto',
          // The group's heading names it.
          decoration: const InputDecoration(),
          items: [
            for (final language in languages.entries)
              DropdownMenuItem(
                value: language.key,
                child: Text(
                  language.key == 'auto'
                      ? _t('System language')
                      : language.value,
                ),
              ),
          ],
          onChanged: busy
              ? null
              : (value) {
                  if (value != null) onUpdate({'language': value});
                },
        ),
        const SizedBox(height: AppSpace.md),
        if (Platform.isWindows) ...[
          () {
            final trayStrings = TrayStrings.of(context, language: language);
            final heading = _Heading('general', trayStrings.tr('Tray icon'));
            for (final key in const [
              'Tray icon',
              'Permanent tray icon',
              'Keep the app icon in the system tray when the window is closed.',
              'Autostart as tray icon',
              'Start silently in the system tray when signing in to Windows.',
            ]) {
              _log!.add(trayStrings.tr(key));
            }
            return heading;
          }(),
          WindowsTraySettingsItems(
            language: language,
            appTitle: 'Maprisma',
            useListTile: true,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        _Heading('appearance', _t('Theme')),
        const SizedBox(height: 12),
        ThemeChoices(
          value: settings['flutter_theme_mode'] as String? ?? 'system',
          enabled: !busy,
          tr: tr,
          desktop: desktopTheme,
          onChanged: (mode) => onUpdate({'flutter_theme_mode': mode}),
        ),
        const SizedBox(height: 12),
        Text(_t('System follows the desktop appearance.')),
        _Heading('appearance', _t('Window')),
        DropdownButtonFormField<String>(
          key: ValueKey('window-mode-${settings['window_mode'] ?? 'auto'}'),
          isDense: dense,
          itemHeight: null,
          initialValue: settings['window_mode'] as String? ?? 'auto',
          isExpanded: true,
          decoration: InputDecoration(labelText: _t('Window')),
          items: [
            for (final (value, label) in const [
              ('auto', 'Automatic: a normal window'),
              ('popup', 'A popup under the bar'),
              ('window', 'A normal window'),
            ])
              DropdownMenuItem(
                value: value,
                enabled: value != 'popup' || popupAvailable,
                child: Text(
                  value == 'popup' && !popupAvailable
                      ? _t('A popup under the bar (only on Omarchy)')
                      : _t(label),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: busy
              ? null
              : (value) {
                  if (value != null) onUpdate({'window_mode': value});
                },
        ),
        const SizedBox(height: 8),
        Text(
          _t(
            'The popup sits at the top right under the bar and closes with Esc or a click elsewhere; the bar icon or starting the app again brings it back. A change applies the next time the window opens.',
          ),
        ),
        const SizedBox(height: AppSpace.md),
        DropdownButtonFormField<String>(
          key: ValueKey('corners-${settings['corners'] ?? 'windows'}'),
          isDense: dense,
          itemHeight: null,
          initialValue:
              const [
                'windows',
                'slight',
                'rounded',
                'square',
              ].contains(settings['corners'])
              ? settings['corners'] as String
              : 'windows',
          isExpanded: true,
          decoration: InputDecoration(labelText: _t('Corners')),
          items: [
            DropdownMenuItem(
              value: 'windows',
              child: Text(
                windowRounding == null
                    ? _t('Like windows')
                    : _t(
                        'Like windows ({0} px)',
                      ).replaceAll('{0}', '$windowRounding'),
              ),
            ),
            DropdownMenuItem(
              value: 'slight',
              child: Text(
                _t(
                  'Slightly rounded ({0} px)',
                ).replaceAll('{0}', '$slightRadius'),
              ),
            ),
            DropdownMenuItem(
              value: 'rounded',
              child: Text(
                _t('Rounded ({0} px)').replaceAll('{0}', '$roundedRadius'),
              ),
            ),
            DropdownMenuItem(value: 'square', child: Text(_t('Square'))),
          ],
          onChanged: busy
              ? null
              : (value) {
                  if (value != null) onUpdate({'corners': value});
                },
        ),
        const SizedBox(height: 8),
        Text(
          _t(
            "Corners of the window, its cards, the map's boxes and every control (buttons, choice boxes, fields). “Like windows” follows the desktop's window corners.",
          ),
        ),
        const SizedBox(height: AppSpace.md),
        DropdownButtonFormField<String>(
          key: ValueKey(
            'skin-${normalizeAppSkin(settings[skinKey] as String?)}',
          ),
          isDense: dense,
          itemHeight: null,
          initialValue: normalizeAppSkin(settings[skinKey] as String?),
          isExpanded: true,
          decoration: InputDecoration(labelText: _t('App skin')),
          items: [
            for (final id in perAppSkins)
              DropdownMenuItem(
                value: id,
                child: Row(
                  children: [
                    if (skinStyle(id) case final st?) ...[
                      Container(
                        key: ValueKey('skin-swatch-$id'),
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: st.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        skinLabel(id, _t),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: busy
              ? null
              : (value) {
                  if (value != null) onUpdate({skinKey: value});
                },
        ),
        const SizedBox(height: 8),
        Text(
          _t(
            'Visual accent for cards and borders; Native keeps your desktop theme untouched.',
          ),
        ),
        const SizedBox(height: AppSpace.md),
        DropdownButtonFormField<int>(
          key: ValueKey('map-light-fps-${settings['map_light_fps'] ?? 20}'),
          isDense: dense,
          isExpanded: true,
          itemHeight: null,
          initialValue: settings['map_light_fps'] as int? ?? 20,
          decoration: InputDecoration(labelText: _t('Map light frame rate')),
          items: [
            for (final fps in [20, 30, 60])
              DropdownMenuItem(
                value: fps,
                child: Text(
                  _t(
                    fps == 20 ? '{0} fps (default)' : '{0} fps',
                  ).replaceAll('{0}', '$fps'),
                ),
              ),
          ],
          onChanged: busy
              ? null
              : (fps) {
                  if (fps != null) onUpdate({'map_light_fps': fps});
                },
        ),
        const SizedBox(height: 8),
        Text(
          _t(
            'Maximum frame rate for map lights. Reduced motion and Lights off stop animation.',
          ),
        ),
        _Heading('general', _t('Agents')),
        Column(
          children: [
            ListTile(
              title: Text(_t('Agents start in')),
              subtitle: Text(
                settings['agent_folder'] as String? ?? _t('Home folder'),
              ),
              trailing: IconButton(
                tooltip: _t('Choose folder…'),
                icon: const Icon(Icons.folder_open),
                onPressed: busy
                    ? null
                    : () async {
                        final chosen = await PopupGuard.around(
                          () => chooseFolder(title: _t('Choose folder')),
                        );
                        if (chosen != null) {
                          await onUpdate({'agent_folder': chosen});
                        }
                      },
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: busy ? null : () => onUpdate({'agent_folder': null}),
                child: Text(_t('Use home folder')),
              ),
            ),
          ],
        ),
        _Heading('general', _t('Rules')),
        ListTile(
          key: const ValueKey('rules-open'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.rule),
          title: Text(_t('What may be done')),
          subtitle: Text(
            _t('Rules for Ask AI and for what you draw on the map.'),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: busy ? null : onRules,
        ),
        const SizedBox(height: AppSpace.md),
        _Heading('agents', _t('Subagents')),
        const SizedBox(height: 16),
        DropdownButtonFormField<int>(
          key: ValueKey('subagents-minutes-${settings['subagents_minutes']}'),
          isDense: dense,
          isExpanded: true,
          itemHeight: null,
          initialValue: settings['subagents_minutes'] as int? ?? 30,
          decoration: InputDecoration(labelText: _t('Finished ones stay')),
          items: [
            for (final minutes in [10, 30, 60, 120])
              DropdownMenuItem(
                value: minutes,
                child: Text(
                  _t(
                    minutes == 30 ? '{0} minutes (default)' : '{0} minutes',
                  ).replaceAll('{0}', '$minutes'),
                ),
              ),
          ],
          onChanged: busy
              ? null
              : (value) {
                  if (value != null) {
                    onUpdate({'subagents_minutes': value});
                  }
                },
        ),
        const SizedBox(height: 8),
        Text(
          _t(
            'How long a subagent that finished stays on the subagents page, dimmed, after it last worked.',
          ),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<int>(
          key: ValueKey('subagents-kept-${settings['subagents_kept']}'),
          isDense: dense,
          isExpanded: true,
          itemHeight: null,
          initialValue: settings['subagents_kept'] as int? ?? 10,
          decoration: InputDecoration(labelText: _t('At most')),
          items: [
            for (final count in [5, 10, 20, 40])
              DropdownMenuItem(
                value: count,
                child: Text(
                  _t(
                    count == 10 ? '{0} subagents (default)' : '{0} subagents',
                  ).replaceAll('{0}', '$count'),
                ),
              ),
          ],
          onChanged: busy
              ? null
              : (value) {
                  if (value != null) {
                    onUpdate({'subagents_kept': value});
                  }
                },
        ),
        const SizedBox(height: 8),
        Text(
          _t(
            'How many finished subagents it keeps, the newest first; working ones are always shown.',
          ),
        ),
        const SizedBox(height: AppSpace.md),
        _Heading('llms', _t('Local LLMs')),
        SwitchListTile(
          title: Text(_t('Start local LLMs with their agents')),
          subtitle: Text(
            _t(
              'When an agent connected to a local LLM starts, its LLM starts too; when the last such agent closes, the LLM stops and its GPU memory is free again. Works with this window closed and after a reboot (user service {0}).',
            ).replaceAll('{0}', unitName),
          ),
          value: settings['providers_with_agents'] as bool? ?? true,
          onChanged: busy
              ? null
              : (value) => onUpdate({'providers_with_agents': value}),
        ),
        if (Platform.isLinux)
          SwitchListTile(
            key: const ValueKey('llama-auto-tune'),
            title: Text(_t('Automatically tune llama.cpp models')),
            subtitle: Text(
              _t(
                'When the GPU is idle, test new models and apply settings in the background. Repeat after changing the llama.cpp build.',
              ),
            ),
            value: settings['llama_auto_tune'] == true,
            onChanged: busy
                ? null
                : (value) => onUpdate({'llama_auto_tune': value}),
          ),
        _Heading('general', _t('Terminals and screenshots')),
        SwitchListTile(
          key: const ValueKey('terminal-tabs'),
          title: Text(_t('Terminal tabs above the map')),
          subtitle: Text(
            _t(
              'While agents run in terminals here: a tab for each, with a dot for working, running or ended, above the map and the terminals. A click shows the terminal.',
            ),
          ),
          value: settings['terminal_tabs'] as bool? ?? true,
          onChanged: busy
              ? null
              : (value) => onUpdate({'terminal_tabs': value}),
        ),
        SwitchListTile(
          key: const ValueKey('screenshot-key'),
          title: Text(_t('F12 saves a screenshot')),
          subtitle: Text(
            _t(
              'A picture of this window is saved, with a note if you like. In a terminal, use the camera symbol below it: programs there may use F12.',
            ),
          ),
          value: settings['screenshot_key'] as bool? ?? true,
          onChanged: busy
              ? null
              : (value) => onUpdate({'screenshot_key': value}),
        ),
        ListTile(
          key: const ValueKey('screenshot-folder'),
          title: Text(_t('Screenshots go to')),
          subtitle: Text(
            settings['screenshot_folder'] as String? ?? '~/Pictures/Maprisma',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (settings['screenshot_folder'] != null)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => onUpdate({'screenshot_folder': null}),
                  child: Text(_t('Default')),
                ),
              IconButton(
                tooltip: _t('Choose folder…'),
                icon: const Icon(Icons.folder_open),
                onPressed: busy
                    ? null
                    : () async {
                        final chosen = await PopupGuard.around(
                          () => chooseFolder(title: _t('Choose folder')),
                        );
                        if (chosen != null) {
                          await onUpdate({'screenshot_folder': chosen});
                        }
                      },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.md),
        _Heading('map', _t('Usage statistics box')),
        const SizedBox(height: 8),
        ..._usageBoxRows(dense),
        const SizedBox(height: AppSpace.md),
        _Heading('map', _t('Activity log')),
        const SizedBox(height: 8),
        SwitchListTile(
          title: Text(_t('AI activity log')),
          value: settings['ai_activity_log'] == true,
          onChanged: busy ? null : (v) => onUpdate({'ai_activity_log': v}),
        ),
        _DecoratedField(
          key: const ValueKey('activity-log-days'),
          label: _t('Keep log for (days)'),
          enabled: !busy,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              isDense: dense,
              isExpanded: true,
              itemHeight: null,
              value: settings['ai_activity_log_days'] as int? ?? 7,
              items: [
                for (final days in <int>{
                  1,
                  2,
                  7,
                  30,
                  90,
                  365,
                  settings['ai_activity_log_days'] as int? ?? 7,
                }.toList()..sort())
                  DropdownMenuItem(
                    value: days,
                    child: Text(
                      days == 7 ? '$days · ${_t('Default')}' : '$days',
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      if (v != null) onUpdate({'ai_activity_log_days': v});
                    },
            ),
          ),
        ),
        SwitchListTile(
          title: Text(_t('Collect activity from agent history')),
          value: settings['ai_activity_import'] != false,
          onChanged: busy
              ? null
              : (value) => onUpdate({'ai_activity_import': value}),
        ),
        SwitchListTile(
          title: Text(_t("Use the agent's request as topic")),
          value: settings['ai_activity_import_topics'] != false,
          onChanged: busy || settings['ai_activity_import'] == false
              ? null
              : (value) => onUpdate({'ai_activity_import_topics': value}),
        ),
        if (helpers?['chosen_id'] case final String id)
          TopicSummariesSwitch(
            helperId: id,
            helperLabel: '${helpers?['chosen_label'] ?? ''}',
            settings: settings,
            enabled: !busy,
            tr: _t,
            onUpdate: onUpdate,
          ),
        if (onOpenReports != null)
          TextButton(
            onPressed: onOpenReports,
            child: Text(_t('Review activity log')),
          ),
        const SizedBox(height: AppSpace.md),
        _Heading('agents', _t('Costs')),
        const SizedBox(height: 16),
        ..._costRows(dense),
        SwitchListTile(
          key: const ValueKey('warn-notify'),
          title: Text(_t('Notify when red')),
          subtitle: Text(
            _t(
              "A desktop notification when an agent's plan limit turns red: once for each limit until it resets.",
            ),
          ),
          value: settings['warn_notify'] as bool? ?? true,
          onChanged: busy ? null : (value) => onUpdate({'warn_notify': value}),
        ),
        const SizedBox(height: AppSpace.md),
        _Heading('helper'),
        ..._helperOverview(),
        _Heading('helper', _t('AI help')),
        const SizedBox(height: 16),
        if (checkers.isEmpty)
          ListTile(
            title: Text(_t('Agent for AI checks')),
            subtitle: Text(_t('None installed')),
          )
        else
          DropdownButtonFormField<String>(
            key: ValueKey('checks-agent-${settings['ai_checks_agent']}'),
            isDense: dense,
            isExpanded: true,
            itemHeight: null,
            initialValue:
                checkers.any((c) => c['command'] == settings['ai_checks_agent'])
                ? settings['ai_checks_agent'] as String
                : checkers.first['command'] as String,
            decoration: InputDecoration(labelText: _t('Agent for AI checks')),
            items: [
              for (final c in checkers)
                DropdownMenuItem(
                  value: c['command'] as String,
                  child: Text('${c['name']}'),
                ),
            ],
            onChanged: busy
                ? null
                : (value) {
                    if (value != null) {
                      onUpdate({'ai_checks_agent': value});
                    }
                  },
          ),
        const SizedBox(height: 8),
        Text(_t('Offered first for AI help; its tokens are used for it.')),
        if (checkers.isNotEmpty)
          Text(
            key: const ValueKey('checks-forward-warning'),
            _t(
              '{0} may pass your question on to other services (for example a cloud model); Maprisma cannot check this.',
            ).replaceAll(
              '{0}',
              '${(checkers.where((c) => c['command'] == settings['ai_checks_agent']).firstOrNull ?? checkers.first)['name']}',
            ),
          ),
        const SizedBox(height: 16),
        SwitchListTile(
          key: const ValueKey('ai-checks'),
          contentPadding: EdgeInsets.zero,
          title: Text(_t('Daily AI checks')),
          subtitle: Text(
            _t(
              'Once a day, an installed agent looks on the web for new versions of your MCP servers and shows them as hints, with “Do it with …” to let it do the update. This uses the agent\'s tokens or plan limits; its detail page shows how many.',
            ),
          ),
          value: settings['ai_checks'] as bool? ?? false,
          onChanged: busy ? null : (value) => onUpdate({'ai_checks': value}),
        ),
        if (mcpChecks != null && (mcpChecks!['servers'] as int? ?? 0) > 0)
          Row(
            children: [
              Expanded(
                child: Text(
                  mcpChecking
                      ? _t('Checking…')
                      : '${_t('MCP server updates')}: ${mcpChecks!['summary']}',
                ),
              ),
              OutlinedButton(
                key: const ValueKey('ai-checks-now'),
                onPressed:
                    busy ||
                        mcpChecking ||
                        mcpChecks!['agent'] == null ||
                        onCheckMcp == null
                    ? null
                    : onCheckMcp,
                child: Text(_t('Check now')),
              ),
            ],
          ),
        const SizedBox(height: 16),
        ..._helperRows(),
        DictationSection(
          settings: settings,
          busy: busy,
          tr: tr,
          onUpdate: onUpdate,
          client: client,
          initialSnapshot: dictation,
        ),
        const SizedBox(height: AppSpace.md),
        _Heading('map', _t('Automatic map scans')),
        const SizedBox(height: 16),
        DropdownButtonFormField<int>(
          key: ValueKey('map-scan-${settings['map_scan_interval']}'),
          isDense: dense,
          isExpanded: true,
          itemHeight: null,
          initialValue: settings['map_scan_interval'] as int? ?? 6,
          decoration: InputDecoration(labelText: _t('Automatic map scans')),
          items: [
            for (final seconds in [0, 6, 15, 30, 60, 120, 300])
              DropdownMenuItem(
                value: seconds,
                child: Text(
                  seconds == 0
                      ? _t('Manual only')
                      : _t('Every {0} seconds').replaceAll('{0}', '$seconds'),
                ),
              ),
          ],
          onChanged: busy
              ? null
              : (value) {
                  if (value != null) {
                    onUpdate({'map_scan_interval': value});
                  }
                },
        ),
        SwitchListTile(
          title: Text(_t('Pause scans while unfocused')),
          value: settings['map_scan_pause_unfocused'] == true,
          onChanged: busy
              ? null
              : (value) => onUpdate({'map_scan_pause_unfocused': value}),
        ),
        Text(
          _t('Automatic scan targets'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        for (final target in const {
          'activity': 'Activity and subagents',
          'agents': 'Agent details',
          'inventory': 'Models, MCP servers and skills',
        }.entries)
          CheckboxListTile(
            title: Text(_t(target.value)),
            value:
                (settings['map_scan_targets'] as List? ??
                        ['activity', 'agents', 'inventory'])
                    .contains(target.key),
            onChanged: busy
                ? null
                : (on) {
                    final next =
                        (settings['map_scan_targets'] as List? ??
                                ['activity', 'agents', 'inventory'])
                            .cast<String>()
                            .toSet();
                    on == true ? next.add(target.key) : next.remove(target.key);
                    onUpdate({'map_scan_targets': next.toList()});
                  },
          ),
        Text(_t('Startup and Refresh scan all targets.')),
        Text(_t('Updates apply only while the map is visible.')),
        const SizedBox(height: AppSpace.md),
        _Heading('map', _t('Map')),
        SwitchListTile(
          key: const ValueKey('map-wheel-zoom'),
          contentPadding: EdgeInsets.zero,
          title: Text(_t('Zoom with mouse wheel')),
          subtitle: Text(
            _t(
              'The wheel scrolls by default. Hold Ctrl to switch between scrolling and zooming. Drag the background to pan.',
            ),
          ),
          value: mapLayout?['wheel_zoom'] == true,
          onChanged: busy || onMapLayout == null
              ? null
              : (on) => onMapLayout!((latest) => {...latest, 'wheel_zoom': on}),
        ),
        SwitchListTile(
          key: const ValueKey('map-3d'),
          contentPadding: EdgeInsets.zero,
          title: Text(_t('3D map layout')),
          subtitle: Text(
            _t(
              'Raised cards, layered boxes, shadowed lines and a depth grid. Off: flat map.',
            ),
          ),
          value: threeD,
          onChanged: busy || onMapLayout == null
              ? null
              : (on) => onMapLayout!((latest) => {...latest, 'three_d': on}),
        ),
        for (final (key, field, title, active) in [
          (
            'map-3d-cards',
            'three_d_cards',
            _t('3D cards'),
            map3dCardsEnabled(mapLayout),
          ),
          (
            'map-3d-group-cards',
            'three_d_group_cards',
            _t('3D group cards'),
            map3dGroupCardsEnabled(mapLayout),
          ),
        ])
          SwitchListTile(
            key: ValueKey(key),
            contentPadding: const EdgeInsetsDirectional.only(
              start: AppSpace.md,
            ),
            title: Text(title),
            value: active,
            onChanged: !threeD || busy || onMapLayout == null
                ? null
                : (on) => onMapLayout!((latest) => {...latest, field: on}),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: AppSpace.md),
          child: Text(
            _t(
              'On slower PCs or without GPU acceleration, turn off both 3D card effects for smoother panning. Activity lights on lines stay unchanged.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        SwitchListTile(
          key: const ValueKey('map-hover-icons'),
          contentPadding: EdgeInsets.zero,
          title: Text(_t('Highlight card icons on hover')),
          value: mapLayout?['hover_icons'] != false,
          onChanged: busy || onMapLayout == null
              ? null
              : (on) =>
                    onMapLayout!((latest) => {...latest, 'hover_icons': on}),
        ),
        if (mapLayout?['hover_icons'] != false)
          ..._hoverColorRows(
            context,
            mapLayout?['hover_color'] as String? ?? defaultHoverColor,
          ),
        const SizedBox(height: 8),
        ..._columnWidthRows(),
        ..._cardBorderRows(context),
        ..._lineColorRows(context),
        for (final layer in layers.entries)
          CheckboxListTile(
            title: Text(_t(layer.value)),
            value: enabled.contains(layer.key),
            onChanged: busy
                ? null
                : (on) {
                    final next = enabled.toSet();
                    on == true ? next.add(layer.key) : next.remove(layer.key);
                    onUpdate({'map_layers': next.toList()});
                  },
          ),
        const SizedBox(height: AppSpace.sm),
        DropdownButtonFormField<String>(
          key: const ValueKey('map-lights'),
          isDense: dense,
          isExpanded: true,
          itemHeight: null,
          initialValue: settings['map_animations'] as String? ?? 'all',
          decoration: InputDecoration(labelText: _t('Map lights')),
          items: [
            for (final e in const {
              'all': 'All lights',
              'agents': 'Agent lights',
              'off': 'Lights off',
            }.entries)
              DropdownMenuItem(value: e.key, child: Text(_t(e.value))),
          ],
          onChanged: busy ? null : (mode) => onUpdate({'map_animations': mode}),
        ),
        const SizedBox(height: AppSpace.md),
        ..._shortcutRows(context),
        ..._changeRows(context),
        if (updater case final u?)
          UpdateSettingsSection(updater: u, language: language),
      ];
      log = _log!;
    } finally {
      _log = null;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WindowHeader(
          title: tr('Settings'),
          tr: tr,
          onBack: busy ? null : onBack,
        ),
        Expanded(
          child: _SettingsPages(
            cards: _sections(items, log),
            tr: tr,
            section: section,
          ),
        ),
      ],
    );
  }

  /// The page's flat list, each heading starting a group of its own, in the
  /// section of the list on the left it names; with what it says, for Find in
  /// Settings.
  List<_SettingsCard> _sections(List<Widget> items, List<Object> log) {
    // What each group says: the texts recorded between two headings. A
    // heading's own title is recorded just before it and belongs to it.
    final said = <List<String>>[[]];
    for (final entry in log) {
      if (entry is _Heading) {
        if (entry.title != null &&
            said.last.isNotEmpty &&
            said.last.last == entry.title) {
          said.last.removeLast();
        }
        said.add([]);
      } else if (entry is String) {
        said.last.add(entry);
      }
    }
    final cards = <_SettingsCard>[];
    var section = 'general';
    String? title;
    var body = <Widget>[];
    var index = 0;
    void close() {
      // The gaps between the old sections are the groups' own gaps now.
      while (body.isNotEmpty &&
          body.last is SizedBox &&
          (body.last as SizedBox).child == null) {
        body.removeLast();
      }
      while (body.isNotEmpty &&
          body.first is SizedBox &&
          (body.first as SizedBox).child == null) {
        body.removeAt(0);
      }
      if (body.isEmpty) return;
      cards.add(
        _SettingsCard(
          section,
          title,
          ListTileTheme(
            contentPadding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: body,
            ),
          ),
          [
            if (section == 'helper') tr('AI Helper'),
            ?title,
            ...index < said.length ? said[index] : const <String>[],
          ],
        ),
      );
    }

    for (final item in items) {
      if (item is _Heading) {
        close();
        index++;
        section = item.section;
        title = item.title;
        body = [];
      } else if (item is DictationSection) {
        close();
        cards.add(_SettingsCard('dictation', null, item, [tr('Dictation')]));
        body = [];
        title = null;
      } else if (item is UpdateSettingsSection) {
        close();
        cards.add(_SettingsCard('updates', null, item, [tr('Updates')]));
        body = [];
        title = null;
      } else {
        body.add(item);
      }
    }
    close();
    return cards;
  }
}

/// A group of Settings: its section on the left, title, body and what it
/// says (searched by Find in Settings).
class _SettingsCard {
  _SettingsCard(this.section, this.title, this.child, this.texts);
  final String section;
  final String? title;
  final Widget child;
  final List<String> texts;
  bool get helperControls => section == 'helper' && title != null;
}

/// The sections of Settings, in the list on the left: key, name, icon.
const _settingsSections = [
  ('general', 'General', Icons.tune),
  ('appearance', 'Appearance', Icons.palette_outlined),
  ('map', 'Map', Icons.hub_outlined),
  ('helper', 'AI Helper', Icons.auto_awesome_outlined),
  ('agents', 'Agents', Icons.smart_toy_outlined),
  ('llms', 'Local LLMs', Icons.memory),
  ('dictation', 'Dictation', Icons.mic_none),
  ('shortcuts', 'Keyboard shortcuts', Icons.keyboard_outlined),
  ('changes', 'Recent changes', Icons.history),
  ('updates', 'Updates', Icons.system_update_alt),
];

/// Settings as a list of sections on the left and the chosen one's groups on
/// the right, with Find in Settings above them: a search shows the groups of
/// every section that say what was typed.
class _SettingsPages extends StatefulWidget {
  const _SettingsPages({required this.cards, required this.tr, this.section});
  final List<_SettingsCard> cards;
  final String? section;
  final String Function(String) tr;
  @override
  State<_SettingsPages> createState() => _SettingsPagesState();
}

class _SettingsPagesState extends State<_SettingsPages> {
  static String _remembered = 'general';
  late String _section = widget.section ?? _remembered;
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _navigationScroll = ScrollController();
  final _helperControls = GlobalKey();

  void _configureHelper() {
    _choose('helper');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _helperControls.currentContext;
      if (mounted && target != null) Scrollable.ensureVisible(target);
    });
  }

  final _selectorFocus = FocusNode();
  final _sectionFocus = {
    for (final section in _settingsSections) section.$1: FocusNode(),
  };
  bool? _compact;
  Size? _layoutSize;
  bool _selectorOpen = false;
  bool _selectorLostFocus = false;

  @override
  void initState() {
    super.initState();
    _selectorFocus.addListener(() {
      if (!_selectorOpen) return;
      if (!_selectorFocus.hasFocus) {
        _selectorLostFocus = true;
      } else if (_selectorLostFocus) {
        // Ignore the initial focus request when opening by pointer. Only
        // returning from the popup means it was dismissed.
        _selectorOpen = false;
      }
    });
  }

  @override
  void didUpdateWidget(_SettingsPages old) {
    super.didUpdateWidget(old);
    if (widget.section != old.section && widget.section != null) {
      _section = _remembered = widget.section!;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    _navigationScroll.dispose();
    _selectorFocus.dispose();
    for (final node in _sectionFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _choose(String section) {
    setState(() {
      _section = _remembered = section;
      _search.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final query = _search.text.trim().toLowerCase();
    final sections = [
      for (final s in _settingsSections)
        if (widget.cards.any((c) => c.section == s.$1)) s,
    ];
    final current = _section == 'all'
        ? 'all'
        : sections.any((s) => s.$1 == _section)
        ? _section
        : sections.firstOrNull?.$1 ?? 'general';
    final all = _section == 'all' && query.isEmpty;
    final shown = all
        ? widget.cards
        : query.isEmpty
        ? [
            for (final c in widget.cards)
              // Keep the established Agents → AI help entry point.
              if (c.section == current ||
                  (current == 'agents' && c.helperControls))
                c,
          ]
        : [
            for (final c in widget.cards)
              if (c.texts.any((t) => t.toLowerCase().contains(query))) c,
          ];
    String nameOf(String key) => tr(
      sections.firstWhere((s) => s.$1 == key, orElse: () => sections.first).$2,
    );
    return LayoutBuilder(
      builder: (context, box) {
        // Reserve enough room for the controls as well as the navigation.
        // Larger desktop text needs the compact layout sooner.
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final compact = box.maxWidth < 840 * scale.clamp(1, 2);
        if (_compact != compact || _layoutSize != box.biggest) {
          final focusedSection = _sectionFocus.entries
              .where((entry) => entry.value.hasFocus)
              .firstOrNull
              ?.key;
          final navigationFocused =
              _selectorOpen ||
              _selectorFocus.hasFocus ||
              focusedSection != null;
          final layoutChanged = _compact != compact;
          _compact = compact;
          _layoutSize = box.biggest;
          if (!compact) _selectorOpen = false;
          // A resize within the compact layout leaves an open section menu
          // its focus (keys and Esc keep going to the menu).
          if (navigationFocused && (layoutChanged || !_selectorOpen)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || _compact != compact) return;
              final target = compact
                  ? _selectorFocus
                  : _sectionFocus[focusedSection ?? current] ??
                        _sectionFocus.values.firstOrNull;
              target?.requestFocus();
              if (target?.context case final context?) {
                Scrollable.ensureVisible(context);
              }
            });
          }
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: compact ? 0 : 260,
              // A Material, so the chosen section's highlight shows on it.
              child: compact
                  ? null
                  : Material(
                      color: colors.surfaceContainerLow,
                      child: Scrollbar(
                        controller: _navigationScroll,
                        child: SingleChildScrollView(
                          controller: _navigationScroll,
                          primary: false,
                          padding: const EdgeInsets.fromLTRB(8, 56, 8, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final s in sections)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Builder(
                                    builder: (context) => ListTile(
                                      key: ValueKey('settings-section-${s.$1}'),
                                      focusNode: _sectionFocus[s.$1],
                                      onFocusChange: (focused) {
                                        if (focused) {
                                          Scrollable.ensureVisible(context);
                                        }
                                      },
                                      leading: Icon(s.$3),
                                      title: Text(tr(s.$2)),
                                      selected:
                                          query.isEmpty && s.$1 == current,
                                      selectedTileColor:
                                          colors.secondaryContainer,
                                      selectedColor:
                                          colors.onSecondaryContainer,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          corners(context),
                                        ),
                                      ),
                                      onTap: () => _choose(s.$1),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Keep the search and content in the same slots on resize so
                  // their controllers, focus and scroll position survive.
                  if (compact)
                    Padding(
                      key: const ValueKey('settings-compact-navigation'),
                      padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
                      child: Semantics(
                        label: tr('Settings'),
                        child: DropdownButton<String>(
                          key: const ValueKey('settings-section-selector'),
                          focusNode: _selectorFocus,
                          onTap: () {
                            _selectorOpen = true;
                            _selectorLostFocus = false;
                          },
                          // As the wide list: no section is marked while a search shows
                          // results from all of them.
                          value: query.isEmpty && current != 'all'
                              ? current
                              : null,
                          hint: Text(tr('Settings')),
                          isExpanded: true,
                          itemHeight: null,
                          selectedItemBuilder: (context) => [
                            for (final s in sections)
                              Tooltip(
                                message: tr(s.$2),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(s.$3),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          tr(s.$2),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                          items: [
                            for (final s in sections)
                              DropdownMenuItem(
                                key: ValueKey(
                                  'settings-section-option-${s.$1}',
                                ),
                                value: s.$1,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(s.$3),
                                      const SizedBox(width: 12),
                                      Expanded(child: Text(tr(s.$2))),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                          onChanged: (section) {
                            _selectorOpen = false;
                            if (section != null) _choose(section);
                          },
                        ),
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 16, 28, 8),
                    child: Align(
                      alignment: Alignment.center,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: TextField(
                          key: const ValueKey('settings-find'),
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, size: 18),
                            hintText: tr('Find in Settings'),
                            suffixIcon: query.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: tr('Clear'),
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: () =>
                                        setState(() => _search.clear()),
                                  ),
                            border: controlBorder(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: KeyedSubtree(
                      key: const ValueKey('settings-content'),
                      child: ListView(
                        key: ValueKey('settings-page-$current-$query'),
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(28, 8, 28, 32),
                        children: [
                          Align(
                            alignment: Alignment.topLeft,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 800),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    all
                                        ? tr('Settings')
                                        : query.isEmpty
                                        ? nameOf(current)
                                        : tr('Find in Settings'),
                                    style: theme.textTheme.headlineSmall,
                                  ),
                                  const SizedBox(height: AppSpace.md),
                                  if (shown.isEmpty)
                                    Text(
                                      tr(
                                        'No setting matches “{0}”',
                                      ).replaceAll('{0}', _search.text.trim()),
                                    ),
                                  for (final c in shown) ...[
                                    if (c.title != null ||
                                        query.isNotEmpty ||
                                        all)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 8,
                                        ),
                                        child: Text(
                                          [
                                            if (query.isNotEmpty || all)
                                              nameOf(c.section),
                                            ?c.title,
                                          ].join(' › '),
                                          style: theme.textTheme.titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                    if (c.helperControls)
                                      KeyedSubtree(
                                        key: _helperControls,
                                        child: c.child,
                                      )
                                    else
                                      c.child,
                                    const SizedBox(
                                      height: 36,
                                    ), // room before the next group
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Where a card of Settings starts, and its title.
class _Heading extends StatelessWidget {
  _Heading(this.section, [this.title]) {
    SettingsView._log?.add(this);
  }

  /// The section of the list on the left it belongs to.
  final String section;

  /// Null: a card with no title.
  final String? title;
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// A column width in pixels; empty means none set. It applies on Enter and
/// when the field loses the keyboard.
class _WidthField extends StatefulWidget {
  const _WidthField({
    super.key,
    required this.label,
    required this.hint,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String label, hint;
  final num? value;
  final bool enabled;
  final ValueChanged<int?> onChanged;

  @override
  State<_WidthField> createState() => _WidthFieldState();
}

class _WidthFieldState extends State<_WidthField> {
  late final _text = TextEditingController(text: _shown);
  final _focus = FocusNode();

  String get _shown => widget.value?.round().toString() ?? '';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _apply();
    });
  }

  @override
  void didUpdateWidget(_WidthField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !_focus.hasFocus) _text.text = _shown;
  }

  /// What the field says, within the limits; false when it is no number.
  (bool, int?) get _typed {
    final text = _text.text.trim();
    final width = int.tryParse(text);
    if (text.isNotEmpty && width == null) return (false, null);
    return (
      true,
      width
          ?.clamp(mapColumnMinWidth.toInt(), mapColumnMaxWidth.toInt())
          .toInt(),
    );
  }

  void _apply() {
    final (valid, next) = _typed;
    if (!valid) {
      _text.text = _shown;
      return;
    }
    if (next?.toString() != _text.text.trim()) {
      _text.text = next?.toString() ?? '';
    }
    if (next != widget.value?.round()) widget.onChanged(next);
  }

  @override
  void dispose() {
    // Leaving Settings ends the field without it losing the keyboard first.
    final (valid, next) = _typed;
    if (valid && next != widget.value?.round()) {
      final changed = widget.onChanged;
      WidgetsBinding.instance.addPostFrameCallback((_) => changed(next));
    }
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    focusNode: _focus,
    enabled: widget.enabled,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(
      labelText: widget.label,
      hintText: widget.hint,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      isDense: true,
    ),
    onSubmitted: (_) => _apply(),
  );
}

const _themeNames = {
  'primary': 'Theme: main colour',
  'secondary': 'Theme: second colour',
  'tertiary': 'Theme: third colour',
  'outline': 'Theme: outline',
};

const _lineKinds = {
  'provider': 'Agent and provider',
  'model': 'Agent and model',
  'serves': 'Provider and model',
  'mcp': 'MCP servers',
  'skills': 'Skills',
};

const _borderColors = [
  '#ffffff',
  '#9e9e9e',
  '#ef5350',
  '#ffa726',
  '#ffee58',
  '#66bb6a',
  '#26c6da',
  '#42a5f5',
  '#ab47bc',
];

/// A field frame around a control that keeps no value of its own (the retention drop-down
/// shows the saved value even when an update fails): focused while its control has the
/// keyboard focus, greyed out while it is disabled, like the form fields next to it.
class _DecoratedField extends StatefulWidget {
  const _DecoratedField({
    super.key,
    required this.label,
    required this.enabled,
    required this.child,
  });

  final String label;
  final bool enabled;
  final Widget child;

  @override
  State<_DecoratedField> createState() => _DecoratedFieldState();
}

class _DecoratedFieldState extends State<_DecoratedField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) => setState(() => _focused = focused),
    child: InputDecorator(
      isFocused: _focused,
      decoration: InputDecoration(
        labelText: widget.label,
        enabled: widget.enabled,
      ),
      child: widget.child,
    ),
  );
}
