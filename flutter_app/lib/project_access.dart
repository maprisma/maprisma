import 'package:material_ui/material_ui.dart';

import 'app_look.dart';

/// Task 104: the three access levels of a team member, what a plan needs
/// that the team can't do, and the steps a run left to the user.

/// The label of an access level (Option B: Levels 0-4 in Maprisma Desktop).
String accessLabel(String mode) => switch (mode) {
  'read-only' => 'Read-only',
  'project-commands' => 'Edit + commands',
  'project-autonomous' => 'Work independently in project',
  'full-unrestricted' => 'Full machine access (highest permissions)',
  _ => 'Edit project files',
};

/// The level a new member gets: Edit files where the profile has it, never
/// the higher-risk Edit + commands on its own.
String defaultAccess(List? modes) {
  final list = [for (final mode in modes ?? const []) '$mode'];
  if (list.isEmpty || list.contains('project-edit')) return 'project-edit';
  if (list.contains('read-only')) return 'read-only';
  return list.first;
}

/// The capability facts of [profile] at [access] (the push variant with
/// Allow push when the profile has one), or null when it declares none.
/// When [effectiveCapabilities] is supplied (from the project view), it takes
/// precedence over the static profile capabilities.
Map<String, bool>? capabilitiesAt(
  Map<String, dynamic>? profile,
  String access, {
  bool allowPush = false,
  Map<String, dynamic>? effectiveCapabilities,
}) {
  final all = effectiveCapabilities ?? profile?['capabilities'];
  if (all is! Map) return null;
  final level =
      (access == 'project-commands' || access == 'project-autonomous') &&
          allowPush &&
          all['project-commands-push'] is Map
      ? 'project-commands-push'
      : access;
  final facts = all[level];
  if (facts is! Map) return null;
  return {for (final e in facts.entries) '${e.key}': e.value == true};
}

/// The capability facts in display order with their labels.
const capabilityLabels = [
  ('shell', 'Run commands'),
  ('outside_project', 'Install outside the project'),
  ('git_commit', 'Commit with git'),
  ('git_push', 'Push with git'),
  ('network', 'Use the network'),
];

/// A plan's need as the user reads it.
String needLabel(Object? need) => switch (need) {
  'edit' => 'Edit files',
  // Not "Build": that key is the app's build variant in the translations.
  'build' => 'Build the project',
  'test' => 'Run tests',
  'install' => 'Install',
  'commit' => 'Commit',
  'push' => 'Push',
  'network' => 'Network access',
  _ => '$need',
};

/// One line for a level: what the agent can do and can't do there.
String capabilityLine(Map<String, bool> facts, String Function(String) tr) {
  final can = [
    if (facts['edit'] == true) tr('Edit files'),
    for (final (fact, label) in capabilityLabels)
      if (facts[fact] == true) tr(label),
  ];
  final cannot = [
    for (final (fact, label) in capabilityLabels)
      if (facts[fact] != true) tr(label),
  ];
  return [
    if (can.isNotEmpty) '${tr('Can')}: ${can.join(', ')}',
    if (cannot.isNotEmpty) '${tr("Can't")}: ${cannot.join(', ')}',
  ].join(' · ');
}

/// The label of the button that changes the team as the gaps suggest, from
/// what it would really change; null when it would change nothing.
String? suggestLabel(List<Map> gaps, List<Map<String, dynamic>> team) {
  const rank = {
    'read-only': 0,
    'project-edit': 1,
    'project-commands': 2,
    'project-autonomous': 3,
    'full-unrestricted': 4,
  };
  var edit = false, commands = false, push = false;
  for (final gap in gaps) {
    final level = gap['suggest_access'];
    if (level is! String || !rank.containsKey(level)) continue;
    final able = {for (final agent in gap['members'] as List? ?? []) '$agent'};
    final raises = team.any(
      (member) =>
          member['role'] != 'reviewer' &&
          able.contains(member['agent']) &&
          (rank[member['access']] ?? 1) < rank[level]!,
    );
    if (raises) {
      if (level == 'project-commands') {
        commands = true;
      } else {
        edit = true;
      }
    }
    if (gap['needs_allow_push'] == true) push = true;
  }
  if (commands && push) return 'Use Edit + commands and Allow push';
  if (commands) return 'Use Edit + commands';
  if (push) return 'Turn on Allow push';
  if (edit) return 'Use Edit project files';
  return null;
}

/// What a gap's suggestion says.
String gapHint(Map gap) => gap['suggest_access'] == null
    ? 'No agent of this team can do this.'
    : gap['needs_allow_push'] == true
    ? 'Possible with Edit + commands and Allow push.'
    : gap['suggest_access'] == 'project-commands'
    ? 'Possible with Edit + commands.'
    : 'Possible with Edit project files.';

/// The amber box above the project's tabs: the planned steps this team can't
/// do with its access, a way to change the access, and approval without them.
class ProjectAccessGaps extends StatelessWidget {
  const ProjectAccessGaps({
    super.key,
    required this.project,
    required this.tr,
    this.useLabel,
    this.onUseSuggested,
    this.onLeaveToMe,
  });

  final Map<String, dynamic> project;
  final String Function(String) tr;

  /// The change button's label ([suggestLabel]); null: no button.
  final String? useLabel;

  /// Changes the members' access as suggested (null: not possible now).
  final VoidCallback? onUseSuggested;

  /// Approves with these steps left to the user (null: not possible now).
  final VoidCallback? onLeaveToMe;

  static List<Map> gapsOf(Map<String, dynamic>? project) => [
    for (final gap in project?['access_gaps'] as List? ?? const [])
      if (gap is Map) gap,
  ];

  @override
  Widget build(BuildContext context) {
    final gaps = gapsOf(project);
    if (gaps.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final label = useLabel;
    return Padding(
      key: const ValueKey('access-gaps'),
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: StatusColors.warnFor(context)),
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
                    Icons.warning_amber,
                    size: 18,
                    color: StatusColors.warnFor(context),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Expanded(
                    child: Text(
                      tr("This team can't: {0}").replaceAll(
                        '{0}',
                        gaps
                            .map((gap) => tr(needLabel(gap['need'])))
                            .join(', '),
                      ),
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.xs),
              for (final gap in gaps)
                Text(
                  '• ${tr(needLabel(gap['need']))}: ${tr(gapHint(gap))}',
                  style: theme.textTheme.bodySmall,
                ),
              if (project['needs_source'] == 'keywords')
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.xs),
                  child: Text(
                    tr('Guessed from the words of the goal and plan.'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: AppSpace.sm),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.xs,
                children: [
                  if (label != null)
                    FilledButton.tonal(
                      key: const ValueKey('access-gaps-use'),
                      onPressed: onUseSuggested,
                      child: Text(tr(label)),
                    ),
                  OutlinedButton(
                    key: const ValueKey('access-gaps-leave'),
                    onPressed: onLeaveToMe,
                    child: Text(tr('Leave these to me')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The steps the last run left undone (a completed run with not_done).
class ProjectStepsLeft extends StatelessWidget {
  const ProjectStepsLeft({
    super.key,
    required this.project,
    required this.tr,
    this.agentName,
  });

  final Map<String, dynamic> project;
  final String Function(String) tr;

  /// An agent's display name from its id.
  final String Function(String id)? agentName;

  static String entryText(
    Map entry,
    String Function(String) tr, [
    String Function(String id)? agentName,
  ]) {
    final agent = '${entry['agent'] ?? ''}';
    final name = agentName?.call(agent) ?? agent;
    return switch (entry['kind']) {
      'gap' => tr(
        "{0} (the team's access doesn't allow it)",
      ).replaceAll('{0}', tr(needLabel(entry['need']))),
      'denied' => tr(
        '{0} stopped at a command it may not run; the rest of its work was not done.',
      ).replaceAll('{0}', name),
      _ => name.isEmpty ? '${entry['text']}' : '$name: ${entry['text']}',
    };
  }

  @override
  Widget build(BuildContext context) {
    if (project['partial'] != true) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      key: const ValueKey('steps-left'),
      padding: const EdgeInsets.only(bottom: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber,
                size: 18,
                color: StatusColors.warnFor(context),
              ),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                child: Text(
                  tr('Done, steps left to you'),
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          for (final entry in project['not_done'] as List? ?? const [])
            if (entry is Map)
              Text(
                '• ${entryText(entry, tr, agentName)}',
                style: theme.textTheme.bodySmall,
              ),
        ],
      ),
    );
  }
}
