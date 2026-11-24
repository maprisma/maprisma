/// Task 104: what a plan needs, what a team's access allows, and the steps a
/// run left undone. Pure functions; the project center calls them with its
/// profile snapshot.
library;

/// The needs a plan can list, in display order, and the capability each one
/// takes (adapters.dart: Adapter.projectCapabilities).
const projectNeeds = [
  'edit',
  'build',
  'test',
  'install',
  'commit',
  'push',
  'network',
];
const needCapability = {
  'edit': 'edit',
  'build': 'shell',
  'test': 'shell',
  'install': 'outside_project',
  'commit': 'git_commit',
  'push': 'git_push',
  'network': 'network',
};

/// The text of the last fenced block named [name] (```name ... ```), or null.
String? lastFencedBlock(String text, String name) {
  final matches = RegExp(
    '^[ \\t]*```[ \\t]*${RegExp.escape(name)}[ \\t]*\\r?\\n([\\s\\S]*?)^[ \\t]*```',
    multiLine: true,
    caseSensitive: false,
  ).allMatches(text);
  return matches.isEmpty ? null : matches.last.group(1);
}

/// The lines of a block: one item per line or comma, list marks removed.
/// "None", "nothing", "n/a" (any case) mean an empty block.
List<String> blockItems(String block, {String separators = '\n'}) => [
  for (final line in block.split(RegExp('[$separators]')))
    if (line.trim().replaceFirst(RegExp(r'^([-*•]|\d+[.)])\s*'), '').trim()
        case final item
        when item.isNotEmpty &&
            !_emptyWords.contains(
              item.toLowerCase().replaceAll(RegExp(r'[().!]'), '').trim(),
            ))
      item,
];

const _emptyWords = {
  'none',
  'nothing',
  'n/a',
  'na',
  '-',
  'all done',
  'nothing left',
};

final _keywords = <String, RegExp>{
  'edit': RegExp(
    r'\b(edit|change|modify|implement|add|fix|write|update|refactor|rename|remove)\b',
  ),
  // Commands and phrases only: "build" and "make" alone are ordinary words
  // ("build a feature", "make it bold") and would ask for shell access.
  'build': RegExp(
    r'\b(compile|cargo build|flutter build|npm run build|make (build|install)|meson|ninja|cmake|makepkg|build (it|the (app|apps|project|package)))\b',
  ),
  'test': RegExp(
    r'\b(cargo test|cargo clippy|clippy|flutter test|npm test|pytest|unittest|test-changed|run (the )?tests?|tests? pass)\b',
  ),
  'install': RegExp(r'\binstall(s|ed|ing)?\b|install\.sh|\bpkexec\b'),
  'commit': RegExp(r'\bcommit(s|ted|ting)?\b'),
  'push': RegExp(r'\bpush(es|ed|ing)?\b'),
  'network': RegExp(r'\b(download|curl|wget|npm install|pip install)\b'),
};

/// What carrying out [plan] needs: the plan's last fenced `needs` block wins
/// (source plan); without one, words of the plan and [brief] (keywords);
/// nothing to read: none.
({List<String> needs, String source}) planNeeds(String plan, String brief) {
  final block = lastFencedBlock(plan, 'needs');
  if (block != null) {
    final named = {
      for (final item in blockItems(block, separators: '\n,'))
        item.toLowerCase(),
    };
    return (
      needs: [
        for (final need in projectNeeds)
          if (named.contains(need)) need,
      ],
      source: 'plan',
    );
  }
  final text = '$plan\n$brief'.toLowerCase();
  if (text.trim().isEmpty) return (needs: const [], source: 'none');
  return (
    needs: [
      for (final need in projectNeeds)
        if (_keywords[need]!.hasMatch(text)) need,
    ],
    source: 'keywords',
  );
}

/// One executing member as the gap check sees it: its agent, the levels its
/// adapter offers and the capabilities per level (feature_routes.dart).
typedef AccessMember = ({
  String agent,
  String level,
  List<String> modes,
  Map<String, Map<String, bool>> capabilities,
});

/// The needs no executing member covers at its level, each with the lowest
/// level that would (`suggest_access`, null when no agent of the team can),
/// the agents that would, and whether only Allow push makes it possible.
List<Map<String, dynamic>> accessGaps(
  List<String> needs,
  List<AccessMember> members,
  bool allowPush,
) {
  bool covers(AccessMember member, String level, String need) =>
      member.capabilities[level]?[needCapability[need]] == true;
  return [
    for (final need in needs)
      if (!members.any((member) => covers(member, member.level, need)))
        (() {
          // The lowest level first; Allow push only when nothing else does.
          for (final (level, push) in [
            ('project-edit', false),
            ('project-commands', allowPush),
            if (!allowPush) ('project-commands', true),
          ]) {
            final able = {
              for (final member in members)
                if (member.modes.contains(level) &&
                    covers(
                      member,
                      push &&
                              member.capabilities.containsKey(
                                'project-commands-push',
                              )
                          ? 'project-commands-push'
                          : level,
                      need,
                    ))
                  member.agent,
            };
            if (able.isNotEmpty) {
              return <String, dynamic>{
                'need': need,
                'members': able.toList(),
                'suggest_access': level,
                'needs_allow_push': push && !allowPush,
              };
            }
          }
          return <String, dynamic>{
            'need': need,
            'members': const <String>[],
            'suggest_access': null,
            'needs_allow_push': false,
          };
        })(),
  ];
}

/// The steps an agent says it left undone: its answer's last fenced
/// `not_done` block, at most [limit] lines of at most 300 characters.
List<String> notDoneItems(String output, {int limit = 20}) {
  final block = lastFencedBlock(output, 'not_done');
  if (block == null) return const [];
  return [
    for (final item in blockItems(block).take(limit))
      item.length > 300 ? '${item.substring(0, 299)}…' : item,
  ];
}

/// How an execution prompt names a level's capabilities.
String capabilityText(Map<String, bool> facts) {
  String yes(String fact) => facts[fact] == true ? 'yes' : 'no';
  return 'edit files: ${yes('edit')}; run commands: ${yes('shell')}; '
      'network: ${yes('network')}; install outside the project: ${yes('outside_project')}; '
      'git commit: ${yes('git_commit')}; git push: ${yes('git_push')}';
}
