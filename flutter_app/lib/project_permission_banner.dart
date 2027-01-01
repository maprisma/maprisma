import 'package:material_ui/material_ui.dart';

import 'app_look.dart';
import 'app_theme.dart' show monoFont;

/// High-visibility interactive banner shown when a running ACP assignment
/// awaits human approval for a tool invocation (`pending_permission`).
class ProjectPermissionBanner extends StatelessWidget {
  const ProjectPermissionBanner({
    super.key,
    required this.project,
    required this.busy,
    required this.tr,
    required this.onDecision,
  });

  final Map<String, dynamic> project;
  final bool busy;
  final String Function(String) tr;
  final void Function(String permissionId, String decision) onDecision;

  @override
  Widget build(BuildContext context) {
    final perm = project['pending_permission'];
    if (perm is! Map) return const SizedBox.shrink();
    final permId = '${perm['id'] ?? ''}';
    if (permId.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final warnColor = StatusColors.warnFor(context);
    final mono = monoFont(context);
    final tool = '${perm['tool'] ?? ''}';
    final kind = '${perm['kind'] ?? ''}';
    final command = '${perm['command'] ?? ''}';
    final paths = [
      for (final raw in perm['paths'] as List? ?? const [])
        if (raw is String && raw.isNotEmpty) raw,
    ];

    return Padding(
      key: const ValueKey('permission-banner'),
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Semantics(
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: warnColor, width: 1.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.security_outlined, size: 18, color: warnColor),
                    const SizedBox(width: AppSpace.xs),
                    Expanded(
                      child: Text(
                        tr('Permission requested'),
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    if (kind.isNotEmpty)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(kind),
                      ),
                  ],
                ),
                if (tool.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xs),
                  Text(tool, style: theme.textTheme.bodyMedium),
                ],
                if (command.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xs),
                  Container(
                    padding: const EdgeInsets.all(AppSpace.xs),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: SelectableText(
                      command,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: mono,
                      ),
                    ),
                  ),
                ],
                if (paths.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xs),
                  for (final path in paths)
                    Text(
                      path,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: mono,
                      ),
                    ),
                ],
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.xs,
                  children: [
                    FilledButton(
                      key: const ValueKey('permission-allow-once'),
                      onPressed: busy
                          ? null
                          : () => onDecision(permId, 'allow_once'),
                      child: Text(tr('Allow once')),
                    ),
                    FilledButton.tonal(
                      key: const ValueKey('permission-allow-run'),
                      onPressed: busy
                          ? null
                          : () => onDecision(permId, 'allow_for_run'),
                      child: Text(tr('Allow for run')),
                    ),
                    OutlinedButton(
                      key: const ValueKey('permission-deny'),
                      onPressed: busy ? null : () => onDecision(permId, 'deny'),
                      child: Text(tr('Deny')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
