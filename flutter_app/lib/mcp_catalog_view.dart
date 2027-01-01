import 'dart:io' show Platform;
import 'package:material_ui/material_ui.dart';
import 'mcp_tools_view.dart';

const _runKind = {
  'npm': 'Program · npm',
  'pypi': 'Program · Python',
  'oci': 'Program · Docker',
  'remote': 'Web service',
};
const _runText = {
  'npm':
      'Runs on this PC with Node.js. npx downloads {0} on its first start and keeps it in its cache.',
  'pypi':
      'Runs on this PC with uv. uvx downloads {0} on its first start into an environment of its own.',
  'oci':
      'Runs on this PC in a Docker container ({0}), apart from your files unless you share a folder.',
  'remote':
      'Runs at {0}. Nothing is installed; what the agents send to it leaves your PC.',
};
const _runners = {
  'npx': 'Node.js (npx) is not installed yet: sudo pacman -S nodejs npm',
  'uvx': 'uv (uvx) is not installed yet: sudo pacman -S uv',
  'docker': 'Docker is not installed yet: sudo pacman -S docker',
};
final _nameRe = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');
const _page = 20;

/// MCP servers to add (mcp.catalog, mcp.search): the recommended ones and the
/// MCP registry's, each with who made it, how it runs and what it needs. The
/// chosen way to run it, filled in, goes to the preview (mcp.option_preview);
/// a test can also start the selected program after explicit confirmation.
class McpCatalogView extends StatefulWidget {
  const McpCatalogView({
    super.key,
    required this.agents,
    required this.busy,
    required this.tr,
    required this.run,
    this.callDirect,
    required this.onPreview,
    required this.onClose,
    this.initialServer,
    this.initialPick,
  });
  final List<Map<String, dynamic>> agents;
  final bool busy;
  final String Function(String) tr;

  /// Starts a service task and returns its result.
  final Future<Map<String, dynamic>> Function(
    String method,
    Map<String, dynamic> params,
  )
  run;

  /// Direct backend call for synchronous/async non-task routes.
  final Future<Map<String, dynamic>> Function(
    String method,
    Map<String, dynamic> params,
  )?
  callDirect;
  final Future<void> Function(Map<String, dynamic> params) onPreview;
  final VoidCallback onClose;

  /// Discover already holds these results. Do not fetch a second catalog.
  final Map<String, dynamic>? initialServer;
  final Map<String, dynamic>? initialPick;

  @override
  State<McpCatalogView> createState() => _McpCatalogViewState();
}

class _McpCatalogViewState extends State<McpCatalogView> {
  int _tab = 0;
  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _catalog;
  final _query = TextEditingController();
  List<Map<String, dynamic>> _found = [];
  final _cursors = <String>[''];
  String _next = '';
  dynamic _total;
  bool _searched = false;
  Map<String, dynamic>? _server, _pick;
  int _option = 0;
  final _fields = <String, TextEditingController>{};
  final _name = TextEditingController();
  final _chosen = <String>{};
  Map<String, dynamic>? _tested;
  bool _testing = false;
  int _revision = 0;
  bool _allowWrite = false;
  String? _keyringNote;

  static final _keyringUriRe = RegExp(
    r'^keyring://maprisma/[A-Za-z0-9_.-]{1,64}/[A-Za-z0-9_.-]{1,64}$',
  );

  bool _isKeyringRef(String value) => _keyringUriRe.hasMatch(value.trim());

  Future<Map<String, dynamic>> _callKeyring(
    String method,
    Map<String, dynamic> params,
  ) => (widget.callDirect ?? widget.run)(method, params);

  String _keyringSlug(String raw, String fallback) {
    final slug = raw
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9_.-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.isEmpty) return fallback;
    return slug.length > 64 ? slug.substring(0, 64) : slug;
  }

  Future<void> _storeInKeyring(Map<String, dynamic> need) async {
    final name = need['name'] as String;
    final ctrl = _fields[name];
    if (ctrl == null) return;
    final secret = ctrl.text.trim();
    if (secret.isEmpty) {
      setState(() {
        _keyringNote = tr('Enter a secret first before saving to the keyring.');
      });
      return;
    }
    if (_isKeyringRef(secret)) {
      setState(() {
        _keyringNote = tr(
          'Already using keyring reference: {0}',
        ).replaceAll('{0}', secret);
      });
      return;
    }
    final provider = _keyringSlug(_name.text, 'mcp');
    final entry = _keyringSlug(name, 'secret');
    try {
      final result = await _callKeyring('mcp.keyring_store', {
        'provider': provider,
        'entry': entry,
        'secret': secret,
      });
      final ref = '${result['ref'] ?? ''}';
      if (mounted &&
          ref.isNotEmpty &&
          _fields[name] == ctrl &&
          ctrl.text.trim() == secret) {
        setState(() {
          _resetTest();
          ctrl.text = ref;
          _keyringNote = tr('Saved to keyring: {0}').replaceAll('{0}', ref);
        });
      }
    } catch (e) {
      if (mounted && _fields[name] == ctrl) setState(() => _keyringNote = '$e');
    }
  }

  Future<void> _pickFromKeyring(Map<String, dynamic> need) async {
    final name = need['name'] as String;
    final ctrl = _fields[name];
    if (ctrl == null) return;
    try {
      final result = await _callKeyring('mcp.keyring_list', {});
      final entries = (result['entries'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      if (!mounted || _fields[name] != ctrl) return;
      if (entries.isEmpty) {
        setState(() {
          _keyringNote = tr('No Maprisma keyring entries found yet.');
        });
        return;
      }
      final picked = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(tr('Select keyring entry')),
          children: [
            for (final item in entries)
              SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop('${item['ref']}'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${item['provider']} / ${item['entry']}'),
                    Text(
                      '${item['ref']}',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
      if (picked != null && mounted && _fields[name] == ctrl) {
        setState(() {
          _resetTest();
          ctrl.text = picked;
          _keyringNote = null;
        });
      }
    } catch (e) {
      if (mounted && _fields[name] == ctrl) setState(() => _keyringNote = '$e');
    }
  }

  String tr(String key) => widget.tr(key);

  @override
  void initState() {
    super.initState();
    if (widget.initialServer case final server?) {
      _open(server, widget.initialPick);
    } else {
      _loadCatalog();
    }
  }

  @override
  void didUpdateWidget(McpCatalogView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialServer != oldWidget.initialServer &&
        widget.initialServer != null) {
      _open(widget.initialServer!, widget.initialPick);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _name.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.run('mcp.catalog', {});
      if (mounted) setState(() => _catalog = result);
    } catch (_) {
      if (mounted) setState(() => _error = tr('Search failed: {0}'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _search(int page) async {
    final query = _query.text.trim();
    if (query.isEmpty) return;
    setState(() {
      if (page == 0) {
        _cursors.removeRange(1, _cursors.length);
        _next = '';
        _found = [];
        _searched = false;
      }
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.run('mcp.search', {
        'query': query,
        'cursor': _cursors[page],
      });
      if (!mounted) return;
      setState(() {
        _found = (result['servers'] as List).cast<Map<String, dynamic>>();
        _next = result['cursor'] as String? ?? '';
        _total = result['total'];
        _searched = true;
        _cursors.removeRange(page + 1, _cursors.length);
        if (_next.isNotEmpty) _cursors.add(_next);
      });
    } catch (_) {
      if (mounted) setState(() => _error = tr('Search failed: {0}'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int get _pageIndex => _cursors.length - (_next.isNotEmpty ? 2 : 1);

  List<Map<String, dynamic>> _options(Map<String, dynamic> server) =>
      (server['options'] as List).cast<Map<String, dynamic>>();

  void _open(Map<String, dynamic> server, Map<String, dynamic>? pick) {
    final options = _options(server);
    final best = options.indexWhere((o) => o['runnable'] == true);
    setState(() {
      _server = server;
      _pick = pick;
      _error = null;
      _name.text = '${server['short']}';
      _chosen
        ..clear()
        ..addAll([
          if (widget.initialServer == null)
            for (final a in widget.agents)
              if (a['mcp'] == true) a['command'] as String,
        ]);
      _useOption(best < 0 ? 0 : best);
    });
  }

  void _resetTest() {
    _revision++;
    _testing = false;
    _allowWrite = false;
    _tested = null;
    _keyringNote = null;
  }

  void _useOption(int index, {String? folder}) {
    _resetTest();
    for (final c in _fields.values) {
      c.dispose();
    }
    _fields.clear();
    _option = index;
    for (final need in _needs) {
      _fields[need['name'] as String] = TextEditingController(
        text: folder ?? '${need['value'] ?? ''}',
      );
    }
  }

  List<Map<String, dynamic>> get _needs => _server == null
      ? const []
      : (_options(_server!)[_option]['needs'] as List)
            .cast<Map<String, dynamic>>();

  bool get _files => _pick?['key'] == 'filesystem';
  Map<String, dynamic> get _current => _options(_server!)[_option];
  bool _readOnly(Map<String, dynamic> option) =>
      _files && (option['args'] as List).contains('--read-only');
  bool get _writeReview => _files && !_readOnly(_current);
  bool get _remote => _current['kind'] == 'remote';

  /// Why the fields cannot be used yet, or null.
  String? get _fieldProblem {
    final missing = [
      for (final n in _needs)
        if (n['required'] == true && _fields[n['name']]!.text.trim().isEmpty)
          '${n['name']}'.startsWith('arg:')
              ? '${n['description']}'
              : '${n['name']}',
    ];
    if (missing.isNotEmpty) {
      return tr('Fill in: {0}').replaceAll('{0}', missing.join(', '));
    }
    if (_writeReview && !_allowWrite) {
      return tr('Review write access first.');
    }
    final leaked = [
      for (final name
          in (_options(_server!)[_option]['on_command_line'] as List)
              .cast<String>())
        if (_fields[name]?.text.trim().isNotEmpty == true) name,
    ];
    if (leaked.isNotEmpty) {
      return tr(
        '{0} would be on the command line, where other users of this PC can read it.',
      ).replaceAll('{0}', leaked.join(', '));
    }
    return null;
  }

  /// Why Preview is off, or null.
  String? get _problem {
    final field = _fieldProblem;
    if (field != null) return field;
    if (!_nameRe.hasMatch(_name.text.trim())) {
      return tr('Letters, digits, - _ . (the agents know it by this name)');
    }
    if (_chosen.isEmpty) {
      return tr('Choose at least one agent.');
    }
    return null;
  }

  String get _testLabel =>
      tr(_remote ? 'Contact service' : 'Start and list tools');

  // Never interpolate a typed value, keyring reference or token into this text.
  String get _template => _remote
      ? '${_current['url']}'
      : [_current['command'], ..._current['args'] as List].join(' ');

  Future<void> _test() async {
    final revision = _revision;
    final approved = await confirmMcpTest(
      context,
      tr: tr,
      title: _testLabel,
      target: _template,
      remote: _remote,
    );
    if (!mounted || !approved || revision != _revision || widget.busy) {
      return;
    }
    setState(() {
      _testing = true;
      _tested = null;
    });
    try {
      final answer = await widget.run('mcp.option_test', {
        'option': _options(_server!)[_option]['option'],
        'values': {for (final e in _fields.entries) e.key: e.value.text},
      });
      if (mounted && revision == _revision) setState(() => _tested = answer);
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() => _tested = {'status': 'failed', 'error': ''});
      }
    } finally {
      if (mounted && revision == _revision) setState(() => _testing = false);
    }
  }

  Future<void> _preview() async {
    await widget.onPreview({
      'option': _options(_server!)[_option]['option'],
      'name': _name.text.trim(),
      'values': {for (final e in _fields.entries) e.key: e.value.text},
      'agents': [
        for (final a in widget.agents)
          if (_chosen.contains(a['command'])) a['command'],
      ],
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.initialServer == null)
              Row(
                children: [
                  if (_server != null)
                    IconButton(
                      tooltip: tr('Back'),
                      onPressed: () => setState(() {
                        _resetTest();
                        _server = null;
                        for (final c in _fields.values) {
                          c.dispose();
                        }
                        _fields.clear();
                      }),
                      icon: const Icon(Icons.arrow_back),
                    ),
                  Expanded(
                    child: Text(tr('MCP servers'), style: text.titleLarge),
                  ),
                  IconButton(
                    tooltip: tr('Close'),
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            if (_server == null)
              Text(
                tr(
                  'New tools for your agents: files, web pages, a browser, GitHub…',
                ),
              ),
            const SizedBox(height: 12),
            if (_server != null)
              _details(context)
            else ...[
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 0, label: Text(tr('Recommended'))),
                  ButtonSegment(value: 1, label: Text(tr('MCP registry'))),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
              const SizedBox(height: 12),
              if (_tab == 1) ..._registry(context) else ..._picks(context),
            ],
            if (_loading) const LinearProgressIndicator(),
            if (_error != null)
              Text(
                _error!.replaceAll('{0}', '').trim(),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _picks(BuildContext context) {
    final catalog = _catalog;
    if (catalog == null) return const [];
    final picks = (catalog['picks'] as List).cast<Map<String, dynamic>>();
    return [
      for (final group in (catalog['groups'] as List).cast<Map>()) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '${group['label']}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        for (final pick in picks.where((p) => p['group'] == group['key']))
          ListTile(
            key: ValueKey('mcp-pick-${pick['key']}'),
            title: Text('${pick['title']}'),
            subtitle: Text("${pick['about']} · ${pick['maker']}"),
            onTap: widget.busy
                ? null
                : () => _open(pick['server'] as Map<String, dynamic>, pick),
          ),
      ],
    ];
  }

  List<Widget> _registry(BuildContext context) {
    final page = _pageIndex;
    final shown = _found.length;
    return [
      TextField(
        key: const ValueKey('mcp-registry-search'),
        controller: _query,
        decoration: InputDecoration(
          labelText: tr('Search servers, e.g. postgres, notion'),
          prefixIcon: const Icon(Icons.search),
        ),
        enabled: !_loading,
        onSubmitted: _loading ? null : (_) => _search(0),
        onChanged: (_) {
          if (!_searched) return;
          setState(() {
            _found = [];
            _next = '';
            _searched = false;
          });
        },
      ),
      Text(tr('Searching may send your words to the MCP registry.')),
      if (_searched && shown == 0) Text(tr('No server found.')),
      if (shown > 0)
        Text(
          tr('Servers found: {0}').replaceAll(
            '{0}',
            _total is int
                ? '$_total'
                : _next.isNotEmpty
                ? tr(
                    'more than {0}',
                  ).replaceAll('{0}', '${page * _page + shown}')
                : '${page * _page + shown}',
          ),
        ),
      for (final server in _found)
        ListTile(
          title: Text(
            '${server['title'] == '' ? server['short'] : server['title']}',
          ),
          subtitle: Text(
            "${(server['publisher'] as Map)['who']} · ${server['description']}",
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: widget.busy ? null : () => _open(server, null),
        ),
      if (_searched && (page > 0 || _next.isNotEmpty))
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: page > 0 && !_loading ? () => _search(page - 1) : null,
              child: Text(tr('‹ Previous {0}').replaceAll('{0}', '$_page')),
            ),
            TextButton(
              onPressed: _next.isNotEmpty && !_loading
                  ? () => _search(page + 1)
                  : null,
              child: Text(tr('Next {0} ›').replaceAll('{0}', '$_page')),
            ),
          ],
        ),
    ];
  }

  // Recommendations use only curated keys. A registry name can look like
  // a built-in suggestion without sharing its provenance or permissions.
  (String, String) get _decision => switch (_pick?['key']) {
    'filesystem' => (
      'You often search a folder.',
      'For one invoice, attach the file instead.',
    ),
    'git' || 'github' => (
      'You work with repositories.',
      'Skip if the agent already has the access it needs.',
    ),
    'chrome-devtools' || 'playwright' => (
      'You need a browser for testing.',
      'Skip if the page contains private information.',
    ),
    'brave-search' || 'fetch' || 'context7' => (
      'You need up-to-date web content.',
      'Skip if the query contains private information.',
    ),
    'memory' => (
      'You want to reuse facts across chats.',
      'Skip if the facts should stay in one chat.',
    ),
    _ => (
      'You need these tools regularly.',
      'Skip if the agent already has the access it needs.',
    ),
  };

  Widget _decisionLine(
    BuildContext context,
    IconData icon,
    String label,
    String advice,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${tr(label)}  ',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: tr(advice)),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _details(BuildContext context) {
    final server = _server!, pick = _pick;
    final text = Theme.of(context).textTheme;
    final options = _options(server);
    final publisher = server['publisher'] as Map;
    final who = pick != null
        ? '${pick['trust']}'
        : switch (publisher['kind']) {
            'github' => tr(
              'GitHub account {0}',
            ).replaceAll('{0}', '${publisher['who']}'),
            'domain' => tr(
              'Domain {0}',
            ).replaceAll('{0}', '${publisher['who']}'),
            _ => '${server['name']}',
          };
    final needs = pick != null
        ? '${pick['needs']}'
        : () {
            final names = {
              for (final n in _needs)
                if (n['required'] == true)
                  '${n['name']}'.startsWith('arg:')
                      ? '${n['description']}'
                      : '${n['name']}',
            }.toList()..sort();
            return names.isEmpty ? tr('nothing to fill in') : names.join(', ');
          }();
    final best = options.indexWhere((o) => o['runnable'] == true);
    final problem = _problem;
    final (fit, skip) = _decision;
    final examples = (pick?['tries'] as List?) ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SelectableText(
          '${server['title'] == '' ? server['short'] : server['title']}',
          style: text.titleLarge,
        ),
        SelectableText(
          pick != null
              ? '${pick['about']}'
              : '${server['description']}'.isEmpty
              ? tr('No description.')
              : '${server['description']}',
          style: text.bodyLarge,
        ),
        if (examples.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SelectableText(
              '${tr('Then ask an agent, e.g.:')} “${_files ? examples.last : examples.first}”',
              style: text.bodyMedium?.copyWith(fontStyle: FontStyle.italic),
            ),
          ),
        _decisionLine(context, Icons.check_circle_outline, 'Good fit', fit),
        _decisionLine(
          context,
          Icons.remove_circle_outline,
          'Alternative',
          skip,
        ),
        const SizedBox(height: 8),
        Text('${tr('Needs')}: $needs'),
        if (pick == null || _remote || _needs.any((n) => n['secret'] == true))
          Text(tr('Check the provider’s sign-in requirements and prices.')),
        const Divider(height: 24),
        Text(who, style: text.titleSmall),
        if (pick == null && publisher['kind'] == 'github')
          Text(
            tr(
              'The registry checked that the publisher owns this GitHub account.',
            ),
          ),
        if (pick == null && publisher['kind'] == 'domain')
          Text(tr('The registry checked that the publisher owns this domain.')),
        Text(
          tr(
            'The publisher name alone cannot tell you whether the code is safe.',
          ),
        ),
        if ('${server['status']}'.isNotEmpty && server['status'] != 'active')
          Text(
            tr(
              'The publisher marked it {0}.',
            ).replaceAll('{0}', '${server['status']}'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(tr('Command and settings')),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText('${server['name']}'),
            if ('${server['version']}'.isNotEmpty || !_remote)
              Text(
                '${tr('Version')}: ${server['version'] == '' ? tr('Unknown') : server['version']}',
              ),
            if ('${server['updated'] ?? ''}'.isNotEmpty)
              Text(
                tr(
                  'Listing updated {0}',
                ).replaceAll('{0}', '${server['updated']}'),
              ),
            for (final (url, label) in [
              (server['website'], 'Website'),
              (server['repository'], 'Open on the web'),
            ])
              if ('$url'.startsWith('https://'))
                SelectableText('${tr(label)}: $url'),
            SelectableText(_template),
          ],
        ),
        const SizedBox(height: 12),
        Text(tr('How it runs'), style: text.titleMedium),
        RadioGroup<int>(
          groupValue: _option,
          onChanged: (i) {
            if (i == null || i == _option) return;
            final folder = _files ? _fields.values.firstOrNull?.text : null;
            setState(() => _useOption(i, folder: folder));
          },
          child: Column(
            children: [
              for (final (i, option) in options.indexed)
                RadioListTile<int>(
                  key: ValueKey('mcp-option-$i'),
                  value: i,
                  title: Text(
                    "${_files ? '${_readOnly(option) ? tr('Read only') : tr('Read and write')} · ' : ''}"
                    '${tr(_runKind[option['kind']] ?? '${option['kind']}')}'
                    '${i == best && options.length > 1 ? ' · ${tr('recommended')}' : ''}',
                  ),
                  subtitle: Text(
                    [
                      tr(_runText[option['kind']] ?? '{0}').replaceAll(
                        '{0}',
                        '${option['label']}'.split(' · ').skip(1).join(' · '),
                      ),
                      if (option['runnable'] != true)
                        tr(
                          (Platform.isWindows
                                  ? null
                                  : _runners[option['command']]) ??
                              'Needs {0}, not installed',
                        ).replaceAll('{0}', '${option['command']}'),
                    ].join('\n'),
                  ),
                ),
            ],
          ),
        ),
        if (!_remote)
          Text(tr('An online agent may send local results to its provider.')),
        if (_files && !options.any(_readOnly))
          Text(tr('Read-only access is unverified for this version.')),
        for (final need in _needs) ...[
          TextField(
            key: ValueKey('mcp-need-${need['name']}'),
            controller: _fields[need['name']],
            obscureText:
                need['secret'] == true &&
                !_isKeyringRef(_fields[need['name']]?.text ?? ''),
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: '${need['name']}'.startsWith('arg:')
                  ? '${need['description']}'
                  : '${need['name']}',
              helperText: [
                if (!'${need['name']}'.startsWith('arg:') &&
                    '${need['description']}'.isNotEmpty)
                  '${need['description']}',
                tr(need['required'] == true ? 'needed' : 'optional'),
              ].join(' · '),
              helperMaxLines: 5,
              hintText: '${need['hint']}',
            ),
            onChanged: (_) => setState(_resetTest),
          ),
          if (need['secret'] == true && Platform.isLinux)
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextButton(
                    key: ValueKey('mcp-need-save-keyring-${need['name']}'),
                    onPressed: widget.busy ? null : () => _storeInKeyring(need),
                    child: Text(tr('Save to keyring')),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextButton(
                    key: ValueKey('mcp-need-pick-keyring-${need['name']}'),
                    onPressed: widget.busy
                        ? null
                        : () => _pickFromKeyring(need),
                    child: Text(tr('Keyring')),
                  ),
                ),
              ],
            ),
        ],
        if (_writeReview)
          CheckboxListTile(
            key: const ValueKey('mcp-allow-write'),
            contentPadding: EdgeInsets.zero,
            title: Text(tr('I understand that this server can change files.')),
            value: _allowWrite,
            onChanged: (v) => setState(() => _allowWrite = v == true),
          ),
        if (_keyringNote != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(_keyringNote!),
          ),
        if (pick != null && '${pick['key_url']}'.isNotEmpty)
          SelectableText('${tr('Where do I get it?')} ${pick['key_url']}'),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('mcp-catalog-name'),
          controller: _name,
          decoration: InputDecoration(
            labelText: tr('Name'),
            helperMaxLines: 4,
            helperText: tr(
              'Letters, digits, - _ . (the agents know it by this name)',
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Text(tr('The agents that get it. More later: draw lines on the map.')),
        for (final agent in widget.agents.where((a) => a['mcp'] == true))
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${agent['name']}'),
            value: _chosen.contains(agent['command']),
            onChanged: (on) => setState(() {
              on == true
                  ? _chosen.add(agent['command'] as String)
                  : _chosen.remove(agent['command']);
            }),
          ),
        if (problem != null)
          Text(
            problem,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_testing) Text(tr('Asking the server…')),
        if (_tested != null) McpToolsResult(answer: _tested!, tr: tr),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            OutlinedButton(
              key: const ValueKey('mcp-catalog-test'),
              onPressed:
                  widget.busy ||
                      _testing ||
                      _fieldProblem != null ||
                      _current['runnable'] != true
                  ? null
                  : _test,
              child: Text(_testLabel),
            ),
            FilledButton(
              onPressed: widget.busy || _testing || problem != null
                  ? null
                  : _preview,
              child: Text(tr('Preview')),
            ),
          ],
        ),
      ],
    );
  }
}
