import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'prompt_picker.dart';

typedef ProjectPromptCall =
    Future<Map<String, dynamic>> Function(
      String operation,
      Map<String, dynamic> params,
    );

const _maxBytes = 16 * 1024;

/// Return a copy. Never bind a project to future edits of its template.
TextEditingValue? insertProjectPrompt(
  TextEditingValue goal,
  String text, {
  bool replace = false,
}) {
  final at =
      goal.selection.isValid && goal.selection.extentOffset <= goal.text.length
      ? goal.selection.extentOffset
      : goal.text.length;
  final combined = replace ? text : goal.text.replaceRange(at, at, text);
  if (utf8.encode(combined).length > _maxBytes) return null;
  return TextEditingValue(
    text: combined,
    selection: TextSelection.collapsed(
      offset: (replace ? 0 : at) + text.length,
    ),
  );
}

class ProjectPrompts extends StatefulWidget {
  const ProjectPrompts({
    super.key,
    required this.call,
    required this.tr,
    required this.goal,
    this.saveText,
  });
  final ProjectPromptCall call;
  final String Function(String) tr;
  final TextEditingValue goal;
  final String? saveText;

  @override
  State<ProjectPrompts> createState() => _ProjectPromptsState();
}

class _ProjectPromptsState extends State<ProjectPrompts> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _nameFocus = FocusNode();
  int? _revision;
  bool _loading = true, _writing = false, _manage = false, _editing = false;
  String? _error, _notice;
  Map<String, dynamic>? _original, _deleted;
  List<Map<String, dynamic>> _saved = [];
  String tr(String s) => widget.tr(s);

  @override
  void initState() {
    super.initState();
    if (widget.saveText != null) {
      _editing = true;
      _body.text = widget.saveText!;
    }
    _read();
  }

  @override
  void dispose() {
    _nameFocus.dispose();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _adopt(Map<String, dynamic> result) {
    final list = (result['prompts'] as List)
        .map((p) => Map<String, dynamic>.from(p as Map))
        .toList();
    _revision = result['revision'] as int;
    _saved = list;
  }

  Future<void> _read({bool failedWrite = false}) async {
    setState(() {
      _revision = null;
      _loading = true;
      _notice = _error = null;
    });
    try {
      final result = await widget.call('prompts_list', {});
      if (!mounted) return;
      _adopt(result);
      if (failedWrite) {
        _error = tr(
          'Could not save your changes. Check the latest prompts and try again.',
        );
      }
      // Never overwrite another editor's revision on a blind retry.
      final old = _original;
      if (old != null &&
          !_saved.any(
            (p) =>
                p['id'] == old['id'] &&
                p['text'] == old['text'] &&
                p['title'] == old['title'] &&
                p['pinned'] == old['pinned'],
          )) {
        _original = null;
        _error = tr(
          'Could not save your changes. Check the latest prompts and try again.',
        );
      }
    } catch (_) {
      if (mounted) _error = tr('Could not load prompts.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _write(Map<String, dynamic> data, {bool delete = false}) async {
    if (_writing || _revision == null) return;
    if (!delete && data['id'] == null && _saved.length >= 100) {
      setState(() => _error = tr('You can save up to 100 prompts.'));
      return;
    }
    setState(() {
      _writing = true;
      _error = _notice = null;
    });
    try {
      final result = await widget.call(
        delete ? 'prompts_delete' : 'prompts_save',
        {'revision': _revision, if (delete) 'id': data['id'] else ...data},
      );
      if (!mounted) return;
      _adopt(result);
      if (widget.saveText != null) {
        Navigator.pop(context, true);
        return;
      }
      _deleted = delete ? data : null;
      _notice = delete ? tr('Prompt deleted.') : tr('Prompt saved.');
      _editing = false;
      _original = null;
    } catch (_) {
      if (mounted) await _read(failedWrite: true);
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  void _edit(PromptChoice item, Map<String, dynamic>? original) {
    setState(() {
      _original = original;
      _editing = true;
      _error = _notice = null;
      _title.text = item.title;
      _body.text = item.text;
    });
    _nameFocus.requestFocus();
  }

  void _save() {
    final title = _title.text.trim(), text = _body.text;
    if (title.isEmpty ||
        utf8.encode(title).length > 120 ||
        text.trim().isEmpty ||
        utf8.encode(text).length > _maxBytes) {
      setState(
        () => _error = tr(
          'Use a title of 1–120 bytes and text of 1–16,384 bytes.',
        ),
      );
      return;
    }
    _write({
      if (_original != null) 'id': _original!['id'],
      'title': title,
      'text': text,
      'pinned': _original?['pinned'] == true,
    });
  }

  void _insert(PromptChoice choice, {bool replace = false}) {
    final result = insertProjectPrompt(
      widget.goal,
      choice.text,
      replace: replace,
    );
    if (result == null) {
      setState(
        () => _error = tr(
          'Your goal would exceed 16,384 bytes. Shorten it or replace the goal.',
        ),
      );
      return;
    }
    Navigator.pop(context, result);
  }

  List<PromptChoice> get _items => [
    for (final pinned in [true, false])
      for (final p in _saved)
        if (p['pinned'] == pinned)
          (
            id: 'mine-${p['id']}',
            title: p['title'] as String,
            text: p['text'] as String,
            group: pinned ? tr('Pinned') : tr('My prompts'),
          ),
    for (final (id, title, text) in [
      (
        'review',
        tr('Review a change'),
        tr(
          'Review the changes in [area]. List risks, missing tests and a short verification plan. Wait for approval before making changes.',
        ),
      ),
      (
        'bug',
        tr('Investigate a bug'),
        tr(
          'Investigate [problem]. Explain how to reproduce it, identify the likely cause and suggest a fix.',
        ),
      ),
      (
        'feature',
        tr('Plan a feature'),
        tr(
          'Plan [feature] for [audience]. Describe the steps, dependencies and how to check the result.',
        ),
      ),
      (
        'release',
        tr('Prepare a release'),
        tr(
          'Review [version] for release. Check changes, tests and open issues. Draft release notes and wait for approval before publishing.',
        ),
      ),
    ])
      (id: id, title: title, text: text, group: tr('Examples')),
  ];

  Widget _actions(PromptChoice item) {
    final p = _saved.where((s) => 'mine-${s['id']}' == item.id).firstOrNull;
    final pinned = p?['pinned'] == true;
    final enabled = _revision != null && !_writing;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!_manage && widget.goal.text.isNotEmpty)
          TextButton(
            onPressed: _writing ? null : () => _insert(item, replace: true),
            child: Text(tr('Replace goal')),
          ),
        if (_manage) ...[
          if (p != null)
            IconButton(
              tooltip: tr('Edit'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: enabled ? () => _edit(item, p) : null,
            ),
          IconButton(
            tooltip: p == null ? tr('Save a copy') : tr('Duplicate'),
            icon: const Icon(Icons.copy_outlined),
            onPressed: enabled ? () => _edit(item, null) : null,
          ),
          if (p != null) ...[
            IconButton(
              tooltip: pinned ? tr('Unpin') : tr('Pin'),
              icon: Icon(pinned ? Icons.push_pin : Icons.push_pin_outlined),
              onPressed: enabled
                  ? () => _write({...p, 'pinned': !pinned})
                  : null,
            ),
            IconButton(
              tooltip: tr('Delete'),
              icon: const Icon(Icons.delete_outline),
              onPressed: enabled ? () => _write(p, delete: true) : null,
            ),
          ],
        ],
      ],
    );
  }

  Widget _editor() => Column(
    children: [
      Expanded(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'Remove sensitive details. Only this title and text are saved locally.',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                autofocus: true,
                focusNode: _nameFocus,
                controller: _title,
                enabled: !_writing,
                decoration: InputDecoration(
                  labelText: tr('Prompt title'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _body,
                enabled: !_writing,
                minLines: 5,
                maxLines: null,
                decoration: InputDecoration(
                  labelText: tr('Prompt text'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      OverflowBar(
        alignment: MainAxisAlignment.end,
        spacing: 8,
        children: [
          TextButton(
            onPressed: _writing
                ? null
                : () {
                    if (widget.saveText != null) {
                      Navigator.pop(context);
                      return;
                    }
                    setState(() {
                      _editing = false;
                      _error = null;
                      _original = null;
                    });
                  },
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: _writing || _revision == null ? null : _save,
            child: Text(
              _original == null ? tr('Save a copy') : tr('Save changes'),
            ),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final deleted = _deleted;
    return PopScope(
      canPop: !_writing,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_writing) Navigator.pop(context);
          },
        },
        child: Dialog(
          insetPadding: const EdgeInsets.all(16),
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 510),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _editing
                      ? (_original == null ? tr('Save as prompt') : tr('Edit'))
                      : tr('Use prompt'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (_loading || _writing) const LinearProgressIndicator(),
                if (_error != null || _notice != null)
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _error ?? _notice!,
                            style: _error == null
                                ? null
                                : TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                          ),
                        ),
                      ),
                      if (_revision == null && !_loading)
                        TextButton(onPressed: _read, child: Text(tr('Retry'))),
                      if (deleted != null && !_editing)
                        TextButton(
                          onPressed: _writing || _revision == null
                              ? null
                              : () => _write({...deleted}..remove('id')),
                          child: Text(tr('Undo')),
                        ),
                    ],
                  ),
                const SizedBox(height: 12),
                Expanded(
                  child: _editing
                      ? _editor()
                      : PromptPicker(
                          items: _items,
                          tr: tr,
                          insertLabel: tr('Insert into goal'),
                          onInsert: _writing || _loading ? null : _insert,
                          actions: _actions,
                          headerAction: FilterChip(
                            selected: _manage,
                            label: Text(tr('Manage prompts')),
                            onSelected: _writing
                                ? null
                                : (value) => setState(() => _manage = value),
                          ),
                          onCancel: () {
                            if (!_writing) Navigator.pop(context);
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
