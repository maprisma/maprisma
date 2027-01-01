import 'package:material_ui/material_ui.dart';

/// The directory listing, the downloaded snapshot and the installation
/// preview are separate decisions. Reading a listing never fetches its files.
class SkillsWebView extends StatefulWidget {
  const SkillsWebView({
    super.key,
    required this.busy,
    required this.tr,
    required this.run,
    required this.onPreview,
    required this.onClose,
    this.initialSkill,
  });

  /// A skills.web_search row selected in Discover.
  final Map<String, dynamic>? initialSkill;
  final bool busy;
  final String Function(String) tr;
  final Future<Map<String, dynamic>> Function(
    String method,
    Map<String, dynamic> params,
  )
  run;
  final Future<void> Function(Map<String, dynamic> params) onPreview;
  final VoidCallback onClose;

  @override
  State<SkillsWebView> createState() => _SkillsWebViewState();
}

class _SkillsWebViewState extends State<SkillsWebView> {
  final _query = TextEditingController();
  List<Map<String, dynamic>>? _found;
  late Map<String, dynamic>? _listing = widget.initialSkill;
  Map<String, dynamic>? _skill;
  List<Map>? _audits;
  String? _error;
  bool _loading = false;
  String? _folder;
  final _chosen = <String>{};

  String tr(String key) => widget.tr(key);
  bool get _busy => widget.busy || _loading;

  @override
  void didUpdateWidget(SkillsWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.initialSkill, next = widget.initialSkill;
    if (old?['repo'] != next?['repo'] ||
        old?['skill_id'] != next?['skill_id']) {
      _listing = next;
      _loading = false;
      _audits = null;
      _skill = null;
      _error = null;
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.isEmpty || _busy) return;
    setState(() {
      _loading = true;
      _error = null;
      _found = null;
    });
    try {
      final result = await widget.run('skills.web_search', {'query': query});
      if (mounted) {
        setState(
          () =>
              _found = (result['skills'] as List).cast<Map<String, dynamic>>(),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = tr('Check your connection and try again.'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _fetch(Map<String, dynamic> listing) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetched = await widget.run('skills.web_fetch', {
        'repo': listing['repo'],
        'skill_id': listing['skill_id'],
        'name': listing['name'],
      });
      if (!mounted || listing != _listing) return;
      final folder = (fetched['targets'] as List).first as String;
      setState(() {
        _skill = fetched;
        _folder = folder;
        _chosen.clear();
      });
    } catch (_) {
      if (mounted && listing == _listing) {
        setState(
          () => _error = tr(
            'Download failed. Try again or choose another source.',
          ),
        );
      }
    } finally {
      if (mounted && listing == _listing) setState(() => _loading = false);
    }
  }

  Future<void> _checkAudits(Map<String, dynamic> listing) async {
    if (_busy) return;
    setState(() {
      _loading = true;
      _audits = null;
    });
    try {
      final result = await widget.run('skills.web_audit', {
        'repo': listing['repo'],
        'skill_id': listing['skill_id'],
      });
      if (mounted && listing == _listing) {
        final rows = (result['audits'] as List).cast<Map>();
        setState(() => _audits = rows);
      }
    } catch (_) {
      if (mounted && listing == _listing) {
        setState(() => _audits = []);
      }
    } finally {
      if (mounted && listing == _listing) setState(() => _loading = false);
    }
  }

  List<Widget> _auditDetails(
    BuildContext context,
    Map<String, dynamic> listing,
  ) {
    final theme = Theme.of(context);
    return [
      Text(
        tr(
          'Check audits sends the repository and skill name to skills.sh. Results may cover a different version.',
        ),
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          key: const ValueKey('skills-web-audits'),
          onPressed: _busy ? null : () => _checkAudits(listing),
          icon: const Icon(Icons.policy_outlined),
          label: Text(tr('Check audits')),
        ),
      ),
      if (_audits?.isEmpty == true)
        Text(
          tr('No audit results available. Check the source and instructions.'),
        ),
      for (final audit in _audits ?? const <Map>[]) ...[
        const SizedBox(height: 8),
        Text(
          "${audit['provider']} · ${audit['date'] == '' ? tr('Unknown') : audit['date']}",
          style: theme.textTheme.labelLarge,
        ),
        Text(
          switch (audit['status']) {
            'pass' => tr('Passed'),
            'warn' => tr('Review recommended'),
            'fail' => tr('Failed'),
            _ => tr('Unknown'),
          },
          style: theme.textTheme.titleSmall?.copyWith(
            color: switch (audit['status']) {
              'warn' => theme.colorScheme.tertiary,
              'fail' => theme.colorScheme.error,
              _ => theme.colorScheme.onSurface,
            },
          ),
        ),
        if ('${audit['summary'] ?? ''}'.isNotEmpty)
          SelectableText('${audit['summary']}'),
      ],
      const SizedBox(height: 12),
    ];
  }

  void _back() {
    setState(() {
      _error = null;
      if (_skill != null) {
        _skill = null;
      } else {
        _listing = null;
        _audits = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final listing = _listing, skill = _skill;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (skill != null ||
                    listing != null && widget.initialSkill == null)
                  IconButton(
                    tooltip: tr('Back'),
                    onPressed: _busy ? null : _back,
                    icon: const Icon(Icons.arrow_back),
                  ),
                Expanded(
                  child: Text(
                    listing == null ? tr('Add skills') : '${listing['name']}',
                    style: text.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: tr('Close'),
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (listing == null) ...[
              Text(tr('Skills teach your agents how to do a task.')),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('skills-web-search'),
                controller: _query,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: tr('Search the web'),
                  hintText: tr('e.g. pdf, docker, testing'),
                  helperText: tr('Search sends your words to skills.sh.'),
                  helperMaxLines: 3,
                  suffixIcon: IconButton(
                    tooltip: tr('Search'),
                    icon: const Icon(Icons.search),
                    onPressed: _busy ? null : _search,
                  ),
                ),
                onSubmitted: (_) => _search(),
              ),
              if (_found != null && _found!.isEmpty)
                Text(tr('No skill found.')),
              for (final found in _found ?? const <Map<String, dynamic>>[])
                ListTile(
                  key: ValueKey('skill-${found['repo']}/${found['skill_id']}'),
                  title: Text('${found['name']}'),
                  subtitle: Text('github.com/${found['repo']}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _busy ? null : () => setState(() => _listing = found),
                ),
            ] else ...[
              SelectableText(
                'github.com/${listing['repo']} · ${listing['skill_id']}',
                style: text.bodySmall,
              ),
              const SizedBox(height: 12),
              if (skill == null)
                ..._metadata(context, listing)
              else
                ..._details(context, skill),
            ],
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _metadata(BuildContext context, Map<String, dynamic> listing) {
    final text = Theme.of(context).textTheme;
    return [
      Text(
        tr(
          'Skills teach agents a task step by step (a PDF, a release, your house style).',
        ),
        style: text.titleMedium,
      ),
      const SizedBox(height: 12),
      Text(
        tr(
          'Useful for repeated tasks. For a single request, try giving the instructions directly.',
        ),
      ),
      if ((listing['installs'] as int? ?? 0) > 0)
        Text(
          tr(
            'Installs on skills.sh: {0}',
          ).replaceAll('{0}', '${listing['installs']}'),
        ),
      const Divider(height: 24),
      ..._auditDetails(context, listing),
      Text(
        tr(
          'Download a temporary copy from GitHub to see what this skill does. Nothing runs or gets installed.',
        ),
      ),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.icon(
          key: const ValueKey('skills-web-download'),
          onPressed: _busy ? null : () => _fetch(listing),
          icon: const Icon(Icons.download_outlined),
          label: Text(tr('Download for review')),
        ),
      ),
    ];
  }

  List<Widget> _details(BuildContext context, Map<String, dynamic> skill) {
    final scripts = (skill['scripts'] as List).cast<String>();
    final targets = (skill['targets'] as List).cast<String>();
    final agents = (skill['agents'] as List).cast<Map>();
    final readers = (skill['readers'] as Map?)?[_folder] as List? ?? const [];
    final names = [
      for (final a in agents)
        if (readers.contains(a['command'])) a['name'],
    ];
    // Agents with one link per skill cannot link a file that has not been
    // installed yet. Ask the user to connect those agents after installation.
    final extra = [
      for (final a in agents)
        if (!readers.contains(a['command']) && a['settings_list'] != false) a,
    ];
    final instructions = '${skill['instructions'] ?? ''}';
    final files = (skill['files'] as List).cast<String>();
    final theme = Theme.of(context);
    return [
      if ('${skill['description'] ?? ''}'.isNotEmpty)
        SelectableText(
          '${skill['description']}',
          style: theme.textTheme.titleMedium,
        ),
      if ('${skill['commit'] ?? ''}'.isNotEmpty)
        SelectableText('${skill['commit']}', style: theme.textTheme.bodySmall),
      const SizedBox(height: 12),
      Text(
        tr(
          'Check the tools, commands and data the instructions ask your agent to use, even if there are no scripts.',
        ),
      ),
      if (scripts.isNotEmpty)
        Text(
          '${tr('Skills may include scripts that agents can run.')} ${scripts.join(', ')}',
          style: TextStyle(color: theme.colorScheme.tertiary),
        ),
      if (instructions.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('SKILL.md', style: theme.textTheme.labelLarge),
        Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.all(12),
          child: SelectableText(
            instructions,
            maxLines: 10,
            style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
          ),
        ),
      ],
      if (skill['instructions_truncated'] == true || instructions.isEmpty)
        Text(
          tr(
            'The instructions are incomplete. Check the original SKILL.md on GitHub before installing.',
          ),
          style: TextStyle(color: theme.colorScheme.error),
        ),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text('${tr('Files')}: ${files.length}'),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SelectableText(files.join('\n')),
          ),
        ],
      ),
      const SizedBox(height: 12),
      ..._auditDetails(context, _listing!),
      DropdownButtonFormField<String>(
        key: const ValueKey('skills-web-into'),
        initialValue: _folder,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('Into')),
        items: [
          for (final t in targets)
            DropdownMenuItem(
              value: t,
              child: Text(t, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: _busy
            ? null
            : (v) => setState(() {
                _folder = v;
                _chosen.clear();
              }),
      ),
      const SizedBox(height: 8),
      SelectableText(_folder ?? ''),
      Text(
        tr(
          'The folder the skill goes to. Agents that read it get the skill at once.',
        ),
      ),
      if (names.isNotEmpty)
        Text(
          '${tr('Used by')} · ${names.join(', ')}',
          style: theme.textTheme.titleSmall,
        )
      else
        Text(tr('No agents detected for this folder.')),
      if (extra.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(tr('Also for'), style: theme.textTheme.titleSmall),
        Text(
          tr(
            'Selected agents will have access to all current and future skills in this folder.',
          ),
        ),
        for (final agent in extra)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${agent['name']}'),
            value: _chosen.contains(agent['command']),
            onChanged: _busy
                ? null
                : (on) => setState(() {
                    on == true
                        ? _chosen.add(agent['command'] as String)
                        : _chosen.remove(agent['command']);
                  }),
          ),
      ],
      Text(tr('For other agents, use Connections after installing.')),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: FilledButton(
          onPressed: _busy || _folder == null
              ? null
              : () => widget.onPreview({
                  'fetched': skill['fetched'],
                  'folder': _folder,
                  'agents': [
                    for (final a in extra)
                      if (_chosen.contains(a['command'])) a['command'],
                  ],
                }),
          child: Text(tr('Review installation')),
        ),
      ),
    ];
  }
}
