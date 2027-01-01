import 'dart:math' show min;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_look.dart';
import 'app_theme.dart' show monoFont;

final _ansiEscape = RegExp(
  r'\x1B(?:\[[0-9;?]*[ -/]*[@-~]|\][^\x07\x1B]*(?:\x07|\x1B\\)|[@-Z\\-_])',
);

/// Strips ANSI CSI/OSC/escape sequences from agent output for clean display.
String stripAnsi(String text) => text.replaceAll(_ansiEscape, '');

/// Human-readable label for a reviewer verdict code.
String verdictLabel(Object? code) => switch (code) {
  'pass' => 'Pass',
  'changes_requested' => 'Changes requested',
  'blocked' => 'Blocked',
  _ => 'Unknown',
};

/// Banner shown when a run is awaiting human acceptance or recorded reviewer verdicts.
class ProjectAcceptanceBanner extends StatelessWidget {
  const ProjectAcceptanceBanner({
    super.key,
    required this.project,
    required this.tr,
    this.onAccept,
    this.onRework,
  });

  final Map<String, dynamic> project;
  final String Function(String) tr;
  final VoidCallback? onAccept;
  final VoidCallback? onRework;

  @override
  Widget build(BuildContext context) {
    final awaiting = project['status'] == 'awaiting_acceptance';
    final verdicts = [
      for (final raw in project['review_verdicts'] as List? ?? const [])
        if (raw is Map) Map<String, dynamic>.from(raw),
    ];
    if (!awaiting && verdicts.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final overall = project['review_verdict'] as String?;
    final blocked = overall == 'blocked' || overall == 'changes_requested';
    final borderColor = blocked
        ? StatusColors.warnFor(context)
        : colors.primary;

    return Padding(
      key: const ValueKey('acceptance-banner'),
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    awaiting
                        ? Icons.fact_check_outlined
                        : Icons.rate_review_outlined,
                    size: 18,
                    color: borderColor,
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Expanded(
                    child: Text(
                      tr(
                        awaiting
                            ? 'Human acceptance required'
                            : 'Reviewer verdict',
                      ),
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  if (overall != null)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(tr(verdictLabel(overall))),
                    ),
                ],
              ),
              if (verdicts.isNotEmpty) ...[
                const SizedBox(height: AppSpace.xs),
                for (final v in verdicts)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '• ${v['agent']}: ${tr(verdictLabel(v['status']))}'
                      '${(v['summary'] as String? ?? '').isNotEmpty ? ' — ${v['summary']}' : ''}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
              if (awaiting) ...[
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.xs,
                  children: [
                    FilledButton(
                      key: const ValueKey('banner-accept'),
                      onPressed: onAccept,
                      child: Text(tr('Accept work')),
                    ),
                    OutlinedButton(
                      key: const ValueKey('banner-rework'),
                      onPressed: onRework,
                      child: Text(tr('Send back for rework')),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Activity-tab panel displaying working-tree changes, unified diff, and
/// human-approved Git commit / push / discard controls.
class ProjectGitPanel extends StatefulWidget {
  const ProjectGitPanel({
    super.key,
    required this.project,
    required this.diff,
    required this.loading,
    required this.busy,
    required this.tr,
    this.onRefreshDiff,
    this.onCommit,
    this.onPush,
    this.onDiscard,
    this.onMerge,
  });

  final Map<String, dynamic> project;
  final Map<String, dynamic>? diff;
  final bool loading;
  final bool busy;
  final String Function(String) tr;
  final VoidCallback? onRefreshDiff;
  final VoidCallback? onCommit;
  final VoidCallback? onPush;
  final VoidCallback? onDiscard;
  final VoidCallback? onMerge;

  @override
  State<ProjectGitPanel> createState() => _ProjectGitPanelState();
}

class _ProjectGitPanelState extends State<ProjectGitPanel> {
  bool _showDiff = false;
  int _lineLimit = 400;

  @override
  void didUpdateWidget(covariant ProjectGitPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.project['id'] != oldWidget.project['id'] ||
        widget.diff != oldWidget.diff) {
      _lineLimit = 400;
    }
  }

  Widget _diffLines(BuildContext context, String rawDiff) {
    final colors = Theme.of(context).colorScheme;
    final okColor = StatusColors.okFor(context);
    final mono = monoFont(context);
    final lines = rawDiff.split('\n');
    final shown = lines.length > _lineLimit
        ? lines.take(_lineLimit).toList()
        : lines;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('git-diff-box'),
          padding: const EdgeInsets.all(AppSpace.sm),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(6),
          ),
          child: SelectableText.rich(
            TextSpan(
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontFamily: mono),
              children: [
                for (var i = 0; i < shown.length; i++) ...[
                  TextSpan(
                    text: i + 1 < shown.length ? '${shown[i]}\n' : shown[i],
                    style: TextStyle(
                      color:
                          shown[i].startsWith('+') &&
                              !shown[i].startsWith('+++')
                          ? okColor
                          : shown[i].startsWith('-') &&
                                !shown[i].startsWith('---')
                          ? colors.error
                          : shown[i].startsWith('@@')
                          ? colors.primary
                          : null,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (lines.length > _lineLimit)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: Row(
              key: const ValueKey('git-diff-line-cap'),
              children: [
                Expanded(
                  child: Text(
                    widget
                        .tr('Showing {0} of {1} lines')
                        .replaceAll('{0}', '${shown.length}')
                        .replaceAll('{1}', '${lines.length}'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  key: const ValueKey('git-diff-show-more'),
                  onPressed: () => setState(() => _lineLimit += 400),
                  child: Text(widget.tr('Show more')),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    final theme = Theme.of(context);
    final diff = widget.diff;
    final isRepo = diff?['is_git_repo'] == true;
    final files = [
      for (final f in diff?['files'] as List? ?? const [])
        if (f is Map) Map<String, dynamic>.from(f),
    ];
    final commits = [
      for (final c in diff?['commits_since_base'] as List? ?? const [])
        if (c is Map) Map<String, dynamic>.from(c),
    ];
    final baseCommit = diff?['base_commit'] as String?;
    final baseDirty = diff?['base_dirty'] == true;
    final hasRemote = diff?['has_remote'] == true;
    final ahead = diff?['ahead'] as int? ?? 0;
    final isWorktree =
        diff?['worktree'] == true || widget.project['worktree_active'] == true;
    final wtBranch =
        diff?['worktree_branch'] ?? widget.project['worktree_branch'];
    final rawDiff = '${diff?['diff'] ?? ''}';
    final canDiscard =
        !widget.busy &&
        (isWorktree ||
            (isRepo &&
                !baseDirty &&
                baseCommit != null &&
                (files.isNotEmpty || commits.isNotEmpty)));

    return Card(
      key: const ValueKey('project-git-panel'),
      margin: const EdgeInsets.only(bottom: AppSpace.md),
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.merge_type, size: 18),
                const SizedBox(width: AppSpace.xs),
                Expanded(
                  child: Text(
                    tr('Git changes'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (isRepo && diff?['branch'] is String)
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpace.xs),
                    child: Text(
                      '${diff!['branch']}'
                      '${baseCommit != null ? ' @ ${baseCommit.substring(0, min(8, baseCommit.length))}' : ''}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                IconButton(
                  key: const ValueKey('git-refresh-diff'),
                  tooltip: tr('Refresh'),
                  onPressed: widget.loading ? null : widget.onRefreshDiff,
                  icon: const Icon(Icons.refresh, size: 18),
                ),
              ],
            ),
            if (isWorktree)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.xs),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Chip(
                    key: const ValueKey('git-worktree-badge'),
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.account_tree_outlined, size: 16),
                    label: Text(
                      '${tr('Isolated worktree')}${wtBranch is String ? ' · $wtBranch' : ''}',
                    ),
                  ),
                ),
              ),
            if (diff == null) ...[
              if (widget.loading)
                Text(tr('Loading git diff…'))
              else
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const ValueKey('git-load-diff'),
                    onPressed: widget.onRefreshDiff,
                    icon: const Icon(Icons.difference_outlined, size: 18),
                    label: Text(tr('Load git diff')),
                  ),
                ),
            ] else if (!isRepo) ...[
              Text(tr('Not a git repository.')),
              if (isWorktree) ...[
                const SizedBox(height: AppSpace.sm),
                OutlinedButton(
                  key: const ValueKey('git-discard-button'),
                  onPressed: canDiscard ? widget.onDiscard : null,
                  child: Text(tr('Discard changes')),
                ),
              ],
            ] else ...[
              if (files.isEmpty && commits.isEmpty)
                Text(tr('No working-tree changes.'))
              else ...[
                if (commits.isNotEmpty) ...[
                  Text(
                    tr('Commits since start'),
                    style: theme.textTheme.labelMedium,
                  ),
                  for (final commit in commits)
                    Text(
                      '• ${(commit['sha'] as String).substring(0, min(8, (commit['sha'] as String).length))} ${commit['subject']}',
                      style: theme.textTheme.bodySmall,
                    ),
                  const SizedBox(height: AppSpace.xs),
                ],
                if (files.isNotEmpty) ...[
                  Text(tr('Changed files'), style: theme.textTheme.labelMedium),
                  for (final file in files.take(100))
                    Text(
                      '${file['status']}  ${file['path']}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: monoFont(context),
                      ),
                    ),
                  if (files.length > 100)
                    Text(
                      tr(
                        '{0} more files',
                      ).replaceAll('{0}', '${files.length - 100}'),
                      style: theme.textTheme.bodySmall,
                    ),
                ],
                if (rawDiff.trim().isNotEmpty) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const ValueKey('git-toggle-diff'),
                      onPressed: () => setState(() => _showDiff = !_showDiff),
                      child: Text(tr(_showDiff ? 'Hide diff' : 'Show diff')),
                    ),
                  ),
                  if (_showDiff) _diffLines(context, rawDiff),
                  if (_showDiff && diff['truncated'] == true)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.xs),
                      child: Text(
                        tr('Diff output truncated.'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                ],
              ],
              const SizedBox(height: AppSpace.sm),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.xs,
                children: [
                  if (isWorktree && widget.onMerge != null)
                    FilledButton(
                      key: const ValueKey('git-merge-button'),
                      onPressed:
                          !widget.busy &&
                              (files.isNotEmpty || commits.isNotEmpty)
                          ? widget.onMerge
                          : null,
                      child: Text(tr('Merge to main checkout')),
                    ),
                  FilledButton.tonal(
                    key: const ValueKey('git-commit-button'),
                    onPressed: !widget.busy && files.isNotEmpty
                        ? widget.onCommit
                        : null,
                    child: Text(tr('Commit changes')),
                  ),
                  FilledButton.tonal(
                    key: const ValueKey('git-push-button'),
                    onPressed:
                        !widget.busy && !isWorktree && hasRemote && ahead > 0
                        ? widget.onPush
                        : null,
                    child: Text(tr('Push to remote')),
                  ),
                  OutlinedButton(
                    key: const ValueKey('git-discard-button'),
                    onPressed: canDiscard ? widget.onDiscard : null,
                    child: Text(tr('Discard changes')),
                  ),
                ],
              ),
              if (baseDirty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: Text(
                    tr(
                      'Cannot discard automatically when starting working tree had uncommitted changes.',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Prompts for a single text value inside a modal dialog while keeping the
/// underlying [TextEditingController] alive until the route exit finishes.
Future<String?> showProjectTextDialog({
  required BuildContext context,
  required String title,
  required String label,
  required String confirmLabel,
  required String cancelLabel,
  required Key fieldKey,
  required Key confirmKey,
  bool allowEmpty = false,
  bool autofocus = false,
  int minLines = 2,
  int maxLines = 4,
}) => showDialog<String>(
  context: context,
  builder: (context) => _ProjectTextDialog(
    title: title,
    label: label,
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
    fieldKey: fieldKey,
    confirmKey: confirmKey,
    allowEmpty: allowEmpty,
    autofocus: autofocus,
    minLines: minLines,
    maxLines: maxLines,
  ),
);

class _ProjectTextDialog extends StatefulWidget {
  const _ProjectTextDialog({
    required this.title,
    required this.label,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.fieldKey,
    required this.confirmKey,
    required this.allowEmpty,
    required this.autofocus,
    required this.minLines,
    required this.maxLines,
  });

  final String title;
  final String label;
  final String confirmLabel;
  final String cancelLabel;
  final Key fieldKey;
  final Key confirmKey;
  final bool allowEmpty;
  final bool autofocus;
  final int minLines;
  final int maxLines;

  @override
  State<_ProjectTextDialog> createState() => _ProjectTextDialogState();
}

class _ProjectTextDialogState extends State<_ProjectTextDialog> {
  final _controller = TextEditingController();

  bool get _canSubmit =>
      widget.allowEmpty || _controller.text.trim().isNotEmpty;

  void _submit() {
    if (_canSubmit) {
      Navigator.pop(context, _controller.text.trim());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit,
    },
    child: AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: widget.fieldKey,
        controller: _controller,
        autofocus: widget.autofocus,
        minLines: widget.minLines,
        maxLines: widget.maxLines,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.cancelLabel),
        ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, _, _) => FilledButton(
            key: widget.confirmKey,
            onPressed: _canSubmit ? _submit : null,
            child: Text(widget.confirmLabel),
          ),
        ),
      ],
    ),
  );
}
