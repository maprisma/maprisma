import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Groups and labels arrive translated and ordered by the owning feature.
/// Selecting a row only previews the text, never sends it or runs a project.
typedef PromptChoice = ({String id, String group, String title, String text});

class PromptPicker extends StatefulWidget {
  const PromptPicker({
    super.key,
    required this.items,
    required this.tr,
    required this.onInsert,
    required this.insertLabel,
    this.actions,
    this.headerAction,
    this.onCancel,
  });

  final List<PromptChoice> items;
  final String Function(String) tr;
  final ValueChanged<PromptChoice>? onInsert;
  final String insertLabel;
  final Widget Function(PromptChoice item)? actions;
  final Widget? headerAction;
  final VoidCallback? onCancel;

  @override
  State<PromptPicker> createState() => _PromptPickerState();
}

class _PromptPickerState extends State<PromptPicker> {
  final _scroll = ScrollController();
  late final _focus = FocusNode(onKeyEvent: _navigate);
  String _query = '';
  String? _selected;

  List<PromptChoice> get _results => widget.items
      .where(
        (item) =>
            item.title.toLowerCase().contains(_query) ||
            item.text.toLowerCase().contains(_query),
      )
      .toList();
  PromptChoice? _current(List<PromptChoice> results) =>
      results.where((p) => p.id == _selected).firstOrNull ??
      results.firstOrNull;

  @override
  void dispose() {
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  double get _line => MediaQuery.textScalerOf(context).scale(22) + 18;

  KeyEventResult _navigate(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent ||
        (key != LogicalKeyboardKey.arrowDown &&
            key != LogicalKeyboardKey.arrowUp)) {
      return KeyEventResult.ignored;
    }
    final results = _results;
    final current = _current(results);
    if (current == null) return KeyEventResult.handled;
    final delta = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
    final index = (results.indexOf(current) + delta).clamp(
      0,
      results.length - 1,
    );
    setState(() => _selected = results[index].id);
    if (_scroll.hasClients) {
      final top = _line * (index + _groupsBefore(results, index));
      final end = top + _line - _scroll.position.viewportDimension;
      _scroll.jumpTo(
        (top < _scroll.offset
                ? top
                : end > _scroll.offset
                ? end
                : _scroll.offset)
            .clamp(0.0, _scroll.position.maxScrollExtent),
      );
    }
    return KeyEventResult.handled;
  }

  int _groupsBefore(List<PromptChoice> results, int index) {
    var count = 0;
    for (var i = 0; i <= index; i++) {
      if (_isHeader(results, i)) count++;
    }
    return count;
  }

  bool _isHeader(List<PromptChoice> items, int i) =>
      items[i].group.isNotEmpty &&
      (i == 0 || items[i].group != items[i - 1].group);

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    final results = _results;
    final current = _current(results);
    final theme = Theme.of(context);
    final rows = <Widget>[
      for (final (i, item) in results.indexed) ...[
        if (_isHeader(results, i))
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              item.group,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        TextButton(
          key: ValueKey('prompt-choice-${item.id}'),
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            backgroundColor: current == item
                ? theme.colorScheme.secondaryContainer
                : null,
            foregroundColor: current == item
                ? theme.colorScheme.onSecondaryContainer
                : theme.colorScheme.onSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: () {
            setState(() => _selected = item.id);
            _focus.requestFocus();
          },
          child: Semantics(
            selected: current == item,
            child: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    ];
    void insert() {
      if (current != null) widget.onInsert?.call(current);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('prompt-search'),
                focusNode: _focus,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  labelText: tr('Search by name or text'),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (value) {
                  setState(() {
                    _query = value.trim().toLowerCase();
                    _selected = null;
                  });
                  if (_scroll.hasClients) _scroll.jumpTo(0);
                },
                onEditingComplete: () {},
                onSubmitted: (_) => insert(),
              ),
            ),
            if (widget.headerAction != null) ...[
              const SizedBox(width: 8),
              widget.headerAction!,
            ],
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: current == null
              ? Center(child: Text(tr('No matching prompts.')))
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 4,
                      child: ListView.builder(
                        controller: _scroll,
                        itemExtent: _line,
                        itemCount: rows.length,
                        itemBuilder: (_, i) => rows[i],
                      ),
                    ),
                    const VerticalDivider(width: 24),
                    Expanded(
                      flex: 5,
                      child: SingleChildScrollView(
                        key: ValueKey('preview-${current.id}'),
                        primary: false,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (current.title != current.text)
                              Semantics(
                                liveRegion: true,
                                child: Text(
                                  current.title,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                            if (widget.actions != null)
                              widget.actions!(current),
                            const SizedBox(height: 8),
                            Semantics(
                              liveRegion: current.title == current.text,
                              child: Text(current.text),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            TextButton(
              onPressed: widget.onCancel ?? () => Navigator.pop(context),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              key: const ValueKey('prompt-insert'),
              onPressed: current == null || widget.onInsert == null
                  ? null
                  : insert,
              child: Text(widget.insertLabel),
            ),
          ],
        ),
      ],
    );
  }
}
