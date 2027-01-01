import 'folder_picker.dart';
import 'health_card.dart';
import 'model_guide.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'window_popup.dart';
import 'runtime_details_card.dart';

typedef ProviderOperation =
    Future<Map<String, dynamic>?> Function(
      String operation,
      Map<String, dynamic> params,
      String title,
    );

String modelSize(num size) {
  if (size >= 1024 * 1024 * 1024) {
    return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(1)} GiB';
  }
  return '${(size / (1024 * 1024)).toStringAsFixed(0)} MiB';
}

class ProvidersView extends StatelessWidget {
  const ProvidersView({
    super.key,
    this.hosted = false,
    required this.data,
    required this.busy,
    required this.tr,
    required this.onOperation,
    required this.onBack,
    this.onRemove,
    this.onDiscover,
    this.onBrowse,
    this.onConfirm,
    this.onInstall,
    this.onMaintenance,
    this.onPerformance,
    this.onDiagnostics,
    this.onCall,
    this.missingModels = const {},
    this.onDisconnectMissing,
  });
  final Map<String, List<Map<String, dynamic>>> missingModels;
  final Future<void> Function(String, String)? onDisconnectMissing;
  final Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)?
  onCall;
  final ValueChanged<Map<String, dynamic>>? onPerformance;
  final ValueChanged<Map<String, dynamic>>? onDiagnostics;
  final bool hosted;
  final Map<String, dynamic> data;
  final bool busy;
  final String Function(String) tr;
  final ProviderOperation onOperation;
  final VoidCallback onBack;
  final VoidCallback? onDiscover;
  final ValueChanged<Map<String, dynamic>>? onBrowse;
  final Future<bool> Function(String, Map<String, dynamic>)? onConfirm;
  final Future<void> Function(String, String)? onRemove;
  final ValueChanged<String>? onInstall;
  final void Function(String key, String action)? onMaintenance;

  Future<bool> _confirm(
    BuildContext context,
    String title,
    Map<String, dynamic> runtime,
  ) => onConfirm?.call(title, runtime) ?? Future.value(false);

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 950),
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (!hosted)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back),
                label: Text(tr('Back')),
              ),
            ),
          if (!hosted)
            Text(
              tr('Providers and models'),
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          if (onDiscover != null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: busy ? null : onDiscover,
                icon: const Icon(Icons.manage_search),
                label: Text(tr('Find existing AI')),
              ),
            ),
          const SizedBox(height: 20),
          for (final folder in data['folders'] as List? ?? [])
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: SelectableText(folder['path'] as String),
              subtitle: Text(
                tr(
                  folder['available'] == true
                      ? 'Models folder'
                      : 'Folder unavailable',
                ),
              ),
            ),
          for (final rt in data['local'] as List? ?? [])
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      rt['name'] as String,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      tr(
                        rt['running'] == true
                            ? 'Running'
                            : rt['installed'] == true
                            ? 'Stopped'
                            : 'Not installed',
                      ),
                    ),
                    if ((rt['address'] as String).isNotEmpty)
                      SelectableText(rt['address'] as String),
                    if ((rt['models_dir'] as String).isNotEmpty)
                      SelectableText(rt['models_dir'] as String),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (rt['installed'] != true &&
                            rt['installable'] == true &&
                            onInstall != null)
                          FilledButton.icon(
                            onPressed: busy
                                ? null
                                : () => onInstall!(rt['key'] as String),
                            icon: const Icon(Icons.download_for_offline),
                            label: Text(tr('Install')),
                          ),
                        if (rt['installed'] == true && onMaintenance != null)
                          for (final (action, label, icon) in const [
                            ('update', 'Update', Icons.update),
                            ('repair', 'Repair', Icons.build_outlined),
                          ])
                            OutlinedButton.icon(
                              key: ValueKey('provider-$action-${rt['key']}'),
                              onPressed: busy
                                  ? null
                                  : () => onMaintenance!(
                                      rt['key'] as String,
                                      action,
                                    ),
                              icon: Icon(icon),
                              label: Text(tr(label)),
                            ),
                        if (rt['can_control'] == true)
                          OutlinedButton.icon(
                            onPressed: busy
                                ? null
                                : () async {
                                    final stop = rt['running'] == true;
                                    if (stop &&
                                        !await _confirm(
                                          context,
                                          '${tr('Stop')} ${rt['name']}?',
                                          rt as Map<String, dynamic>,
                                        )) {
                                      return;
                                    }
                                    await onOperation(
                                      stop ? 'runtime.stop' : 'runtime.start',
                                      {'key': rt['key']},
                                      '${tr(stop ? 'Stop' : 'Start')} ${rt['name']}',
                                    );
                                  },
                            icon: Icon(
                              rt['running'] == true
                                  ? Icons.stop
                                  : Icons.play_arrow,
                            ),
                            label: Text(
                              tr(rt['running'] == true ? 'Stop' : 'Start'),
                            ),
                          ),
                        if (rt['installed'] == true && onDiagnostics != null)
                          OutlinedButton.icon(
                            key: ValueKey('diagnostics-${rt['key']}'),
                            onPressed: busy
                                ? null
                                : () => onDiagnostics!(
                                    rt as Map<String, dynamic>,
                                  ),
                            icon: const Icon(Icons.monitor_heart_outlined),
                            label: Text(tr('Diagnostics')),
                          ),
                        if (rt['configurable'] == true && onPerformance != null)
                          OutlinedButton.icon(
                            key: ValueKey('performance-${rt['key']}'),
                            onPressed: busy
                                ? null
                                : () => onPerformance!(
                                    rt as Map<String, dynamic>,
                                  ),
                            icon: const Icon(Icons.speed),
                            label: Text(tr('Tune for this PC')),
                          ),
                        if (rt['can_import'] == true)
                          OutlinedButton.icon(
                            onPressed: busy
                                ? null
                                : () async {
                                    final file = await PopupGuard.around(
                                      () => openFile(
                                        acceptedTypeGroups: [
                                          const XTypeGroup(
                                            label: 'GGUF',
                                            extensions: ['gguf'],
                                          ),
                                        ],
                                      ),
                                    );
                                    if (file != null) {
                                      await onOperation('model.import', {
                                        'key': rt['key'],
                                        'path': file.path,
                                      }, tr('Import model'));
                                    }
                                  },
                            icon: const Icon(Icons.file_open_outlined),
                            label: Text(tr('Import model')),
                          ),
                        if ((rt['download'] as String).isNotEmpty)
                          OutlinedButton.icon(
                            onPressed: busy
                                ? null
                                : () => onBrowse?.call(
                                    rt as Map<String, dynamic>,
                                  ),
                            icon: const Icon(Icons.download),
                            label: Text(tr('Download model')),
                          ),
                      ],
                    ),
                    if (onCall != null && rt['installed'] == true)
                      RuntimeDetailsCard(
                        key: ValueKey('runtime-details-${rt['key']}'),
                        runtime: rt['key'] as String,
                        call: onCall!,
                        tr: tr,
                      ),
                    if (onCall != null && rt['installed'] == true)
                      HealthCard(
                        key: ValueKey('health-${rt['key']}'),
                        method: 'providers.health',
                        params: {'key': rt['key']},
                        call: onCall!,
                        tr: tr,
                      ),
                    Builder(
                      builder: (context) {
                        final missing =
                            missingModels[rt['key'] as String? ?? ''] ??
                            const [];
                        final installedCount = (rt['models'] as List).length;
                        final label = missing.isEmpty
                            ? '${tr('Models')} ($installedCount)'
                            : '${tr('Models')} ($installedCount · ${missing.length} ${tr('missing')})';
                        return ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          initiallyExpanded:
                              installedCount == 0 && missing.isNotEmpty,
                          title: Text(label),
                          children: [
                            for (final item in missing)
                              ListTile(
                                leading: Icon(
                                  Icons.warning_amber_rounded,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                                title: Text(item['label'] as String? ?? ''),
                                subtitle: Text(
                                  [
                                    tr('This model is no longer on this PC.'),
                                    if ((item['agents'] as List? ?? const [])
                                        .isNotEmpty)
                                      (item['agents'] as List).join(', '),
                                  ].join(' · '),
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                                trailing: onDisconnectMissing == null
                                    ? null
                                    : TextButton(
                                        onPressed: busy
                                            ? null
                                            : () => onDisconnectMissing!(
                                                'runtime:${rt['key']}',
                                                item['id'] as String,
                                              ),
                                        child: Text(tr('Disconnect')),
                                      ),
                              ),
                            for (final model in rt['models'] as List)
                              ListTile(
                                title: Text(model as String),
                                trailing:
                                    rt['can_load'] != true &&
                                        ((rt['removable'] as String? ?? '')
                                                .isEmpty ||
                                            onRemove == null)
                                    ? null
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (rt['can_load'] == true)
                                            IconButton(
                                              tooltip: tr('Load'),
                                              icon: const Icon(
                                                Icons.play_arrow,
                                              ),
                                              onPressed: busy
                                                  ? null
                                                  : () => onOperation(
                                                      'model.load',
                                                      {
                                                        'key': rt['key'],
                                                        'model': model,
                                                      },
                                                      tr('Load'),
                                                    ),
                                            ),
                                          if (rt['can_load'] == true)
                                            IconButton(
                                              tooltip: tr('Unload'),
                                              icon: const Icon(
                                                Icons.eject_outlined,
                                              ),
                                              onPressed: busy
                                                  ? null
                                                  : () async {
                                                      if (await _confirm(
                                                        context,
                                                        '${tr('Unload')} $model?',
                                                        rt
                                                            as Map<
                                                              String,
                                                              dynamic
                                                            >,
                                                      )) {
                                                        await onOperation(
                                                          'model.unload',
                                                          {
                                                            'key': rt['key'],
                                                            'model': model,
                                                          },
                                                          tr('Unload'),
                                                        );
                                                      }
                                                    },
                                            ),
                                          if ((rt['removable'] as String? ?? '')
                                                  .isNotEmpty &&
                                              onRemove != null)
                                            IconButton(
                                              tooltip: tr('Remove model'),
                                              icon: const Icon(
                                                Icons.delete_outline,
                                              ),
                                              onPressed: busy
                                                  ? null
                                                  : () => onRemove!(
                                                      rt['key'] as String,
                                                      model,
                                                    ),
                                            ),
                                        ],
                                      ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 20),
          Text(tr('Online'), style: Theme.of(context).textTheme.titleLarge),
          for (final provider in data['online'] as List? ?? [])
            ListTile(
              leading: const Icon(Icons.cloud_outlined),
              title: Text(provider['name'] as String),
            ),
        ],
      ),
    ),
  );
}

class ModelBrowser extends StatefulWidget {
  const ModelBrowser({
    super.key,
    this.hosted = false,
    required this.runtime,
    required this.tr,
    required this.onOperation,
    required this.onClose,
    this.onAsk,
    this.hardware,
  });
  final ValueChanged<String>? onAsk;
  final Map<String, dynamic>? hardware;
  final bool hosted;
  final VoidCallback onClose;
  final Map<String, dynamic> runtime;
  final String Function(String) tr;
  final ProviderOperation onOperation;
  @override
  State<ModelBrowser> createState() => _ModelBrowserState();
}

// Repository names are hints for browsing only. Never derive a download
// identifier from a display label. Keep model generation and tuning visible.
String _family(String id) {
  final model = id.split('/').last;
  final capacity = RegExp(
    r'[-_.](?:\d+x)?\d+(?:\.\d+)?[bm](?:[-_.]|$)',
    caseSensitive: false,
  ).firstMatch(model);
  if (capacity != null && capacity.start > 0) {
    return model.substring(0, capacity.start);
  }
  return model.replaceFirst(RegExp(r'[-_.]gguf$', caseSensitive: false), '');
}

String _version(Map file) {
  final name = (file['name'] as String).replaceFirst(
    RegExp(r'\.gguf$', caseSensitive: false),
    '',
  );
  final quant = file['quant'] as String? ?? '';
  if (quant.isEmpty) return name;
  return name.replaceFirst(
    RegExp('[-_.]${RegExp.escape(quant)}\$', caseSensitive: false),
    '',
  );
}

String _precisionNote(String quant, String Function(String) tr) {
  final code = quant.toUpperCase();
  if (const {'F16', 'BF16', 'F32'}.contains(code)) {
    return tr('High precision. Allow extra memory for these large files.');
  }
  if (const {'MXFP4', 'NVFP4'}.contains(code)) {
    return tr('4-bit floating point. Check that your provider supports it.');
  }
  final bits = RegExp(r'^I?Q([1-8])(?:_|$)').firstMatch(code)?[1];
  return switch (bits) {
    '1' ||
    '2' ||
    '3' => tr('Very compact. Answers may lose detail or accuracy.'),
    '4' => tr('A good starting point for chat when memory is limited.'),
    '5' || '6' => tr(
      'More detail than 4-bit versions, usually with higher memory use.',
    ),
    '7' ||
    '8' => tr('Light compression. Keeps more detail but needs more memory.'),
    _ => tr('Precision unknown. Check the model card before downloading.'),
  };
}

class _ModelBrowserState extends State<ModelBrowser> {
  final _query = TextEditingController();
  final _pullName = TextEditingController();
  String _task = 'general';
  Map<String, dynamic>? _hardware;
  List<Map> _repos = [];
  List<Map> _files = [];
  String? _repo;
  String? _into;
  String? _searchTerm;
  String? _error;
  bool _busy = false;
  bool get _pullProvider => widget.runtime['download'] == 'pull';
  String tr(String key) => widget.tr(key);

  @override
  void dispose() {
    _query.dispose();
    _pullName.dispose();
    super.dispose();
  }

  Future<void> _pickFolder() async {
    if (_busy) return;
    final current = _into ?? '${widget.runtime['models_dir'] ?? ''}';
    final picked = await PopupGuard.around(
      () => chooseFolder(
        title: tr('Choose model folder'),
        initialDirectory: current.isNotEmpty ? current : null,
      ),
    );
    if (picked != null && picked.isNotEmpty && mounted) {
      setState(() => _into = picked);
    }
  }

  Future<void> _run(
    String operation,
    Map<String, dynamic> params,
    String title,
    void Function(Map<String, dynamic>) success,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.onOperation(operation, params, tr(title));
      if (mounted && result != null) success(result);
    } catch (_) {
      if (mounted) {
        _error = tr('Could not complete the request. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _downloaded(Map result) {
    if (result['ok'] == true) widget.onClose();
  }

  void _pull() {
    final chosen = _pullName.text.trim();
    if (chosen.isEmpty || _busy) return;
    _run(
      'models.pull',
      {'key': widget.runtime['key'], 'name': chosen},
      'Download model',
      _downloaded,
    );
  }

  void _search() {
    final query = _query.text.trim();
    if (query.isEmpty || _busy) return;
    // Never pass a pasted URL, its query string or a token to the service.
    // Only the canonical repository ID can be used to list files.
    if (query.contains('://')) {
      final url = Uri.tryParse(query);
      if (url == null ||
          url.scheme != 'https' ||
          url.host != 'huggingface.co' ||
          url.userInfo.isNotEmpty ||
          url.pathSegments.length < 2 ||
          !url.pathSegments
              .take(2)
              .every(
                (part) =>
                    RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,95}$').hasMatch(part),
              )) {
        setState(
          () => _error = tr('Enter a model name or a Hugging Face model link.'),
        );
        return;
      }
      final repo = url.pathSegments.take(2).join('/');
      _query.text = repo;
      _select(repo, direct: true);
      return;
    }
    _run('models.search', {'query': query}, 'Search models', (result) {
      _repos = (result['repos'] as List? ?? []).cast<Map>();
      _searchTerm = query;
      _files = [];
      _repo = null;
    });
  }

  void _select(String repo, {bool direct = false}) {
    _run('models.files', {'repo': repo}, 'Model files', (result) {
      if (direct) {
        _repos = [
          {'id': repo},
        ];
        _searchTerm = repo;
      }
      _hardware = (result['hardware'] as Map?)?.cast<String, dynamic>();
      _files = (result['files'] as List? ?? []).cast<Map>();
      _repo = repo;
    });
  }

  String? _blocked(Map file) {
    if (file['download_issue'] == 'incomplete') {
      return tr('This download is missing one or more parts.');
    }
    if (file['download_issue'] != null ||
        _files.where((f) => f['name'] == file['name']).length > 1) {
      return tr('Several files share this name. Choose another version.');
    }
    if (!_pullProvider) return null;
    final paths = file['paths'] as List? ?? const [];
    final quant = (file['quant'] as String? ?? '').toUpperCase();
    if (file['pull_issue'] != null ||
        paths.length != 1 ||
        paths.first.toString().contains('/') ||
        quant.isEmpty ||
        _files.where((f) => '${f['quant']}'.toUpperCase() == quant).length >
            1) {
      return tr(
        'Ollama needs a single top-level file with a unique precision tag.',
      );
    }
    return null;
  }

  void _download(Map file) {
    if (_busy || _repo == null || _blocked(file) != null) return;
    _run(
      'models.download',
      {
        'key': widget.runtime['key'],
        'repo': _repo,
        'file': file['name'],
        'size': file['size'],
        if (_into != null && _into!.isNotEmpty) 'into': _into,
      },
      'Download model',
      _downloaded,
    );
  }

  Widget _folder(BuildContext context) {
    final folder = _into ?? '${widget.runtime['models_dir'] ?? ''}';
    if (widget.runtime['download'] != 'file' && folder.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          const Icon(Icons.folder_outlined, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Tooltip(
              message: folder,
              child: Text(
                "${tr('Model folder')}: ${folder.isEmpty ? tr('not set') : folder}",
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          if (widget.runtime['download'] == 'file')
            IconButton(
              key: const ValueKey('model-browser-folder'),
              tooltip: tr('Choose folder…'),
              onPressed: _busy ? null : _pickFolder,
              icon: const Icon(Icons.drive_folder_upload_outlined),
            ),
        ],
      ),
    );
  }

  Widget _searchBox() => Row(
    children: [
      Expanded(
        child: TextField(
          key: const PageStorageKey('model-search'),
          controller: _query,
          enabled: !_busy,
          decoration: InputDecoration(
            labelText: tr('Search Hugging Face'),
            hintText: 'Qwen3, Gemma, Mistral…',
          ),
          onSubmitted: (_) => _search(),
        ),
      ),
      IconButton(
        tooltip: tr('Search'),
        onPressed: _busy ? null : _search,
        icon: const Icon(Icons.search),
      ),
    ],
  );

  Widget _byName() => ExpansionTile(
    key: const PageStorageKey('pull-by-name'),
    tilePadding: EdgeInsets.zero,
    title: Text(tr('Download by name')),
    children: [
      TextField(
        key: const PageStorageKey('model-pull-name'),
        controller: _pullName,
        enabled: !_busy,
        decoration: InputDecoration(
          labelText: tr('Model name'),
          hintText: 'qwen3:8b',
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          onPressed: _busy ? null : _pull,
          icon: const Icon(Icons.download),
          label: Text(tr('Download by name')),
        ),
      ),
    ],
  );

  Widget _heading(BuildContext context, String label) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 6),
    child: Semantics(
      header: true,
      child: Text(label, style: Theme.of(context).textTheme.titleSmall),
    ),
  );

  List<String> get _examples => switch (_task) {
    'coding' => ['Coder', 'CodeGemma', 'StarCoder'],
    'vision' => ['Qwen-VL', 'Gemma 3', 'LLaVA'],
    'writing' => ['Instruct', 'Mistral', 'Gemma'],
    'tools' => ['Function calling', 'Tool use', 'Qwen3'],
    'reasoning' => ['Reasoning', 'DeepSeek-R1', 'Thinking'],
    _ => ['Qwen3', 'Gemma', 'Mistral'],
  };

  bool _matchesTask(Map repo) {
    // Match advertised capabilities. For writing and coding only the name
    // provides a hint, so never exclude models that don't match.
    final model = (repo['id'] as String).split('/').last;
    return switch (_task) {
      'writing' => RegExp(
        r'(^|[-_.])(instruct|chat|writer|writing)([-_.]|$)',
        caseSensitive: false,
      ).hasMatch(model),
      'coding' => RegExp(
        r'(^|[-_.])(code|coder|codellama|codegemma|starcoder\d*)([-_.]|$)',
        caseSensitive: false,
      ).hasMatch(model),
      'vision' || 'reasoning' || 'tools' => repo[_task] == true,
      _ => false,
    };
  }

  Widget _repoTile(BuildContext context, Map repo) {
    final id = repo['id'] as String;
    final selected = _repo == id;
    final params = repo['params'] as num? ?? 0;
    final summary = [
      if (params > 0)
        params >= 1000000000
            ? '${(params / 1000000000).toStringAsFixed(1)}B'
            : '${(params / 1000000).round()}M',
      if (_matchesTask(repo)) tr('Possible match'),
      if (repo['vision'] == true) tr('Image understanding'),
      if (repo['tools'] == true) tr('Tools'),
      if (repo['reasoning'] == true) tr('Reasoning'),
      if (repo['mtp'] == true) 'MTP',
    ];
    return ListTile(
      key: ValueKey('model-repo-$id'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      selected: selected,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
      title: Text(id),
      subtitle: summary.isEmpty ? null : Text(summary.join(' · ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: _busy ? null : () => _select(id),
    );
  }

  List<Widget> _repositories(BuildContext context) {
    final groups = <String, List<Map>>{};
    for (final repo in [
      ..._repos.where(_matchesTask),
      ..._repos.where((repo) => !_matchesTask(repo)),
    ]) {
      groups
          .putIfAbsent(_family(repo['id'] as String).toLowerCase(), () => [])
          .add(repo);
    }
    return [
      if (_searchTerm == null) ...[
        const SizedBox(height: 16),
        Text(tr('Enter a model name or a Hugging Face model link.')),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final example in _examples)
              ActionChip(
                label: Text(example),
                onPressed: _busy
                    ? null
                    : () {
                        _query.text = example;
                        _search();
                      },
              ),
          ],
        ),
      ] else if (_repos.isEmpty)
        _heading(context, tr('No models found. Try a different name.'))
      else
        for (final group in groups.values) ...[
          if (group.length > 1)
            _heading(context, _family(group.first['id'] as String)),
          for (final repo in group) _repoTile(context, repo),
        ],
    ];
  }

  num _memory(String key) {
    final value = _hardware?[key] ?? widget.hardware?[key];
    return value is num && value > 0 ? value : 0;
  }

  // Never add RAM and VRAM: they can be shared. Total VRAM does not
  // tell us how much is already in use.
  bool _fits(Map file, String key) {
    final size = file['size'] as num;
    return size > 0 && size < _memory(key) * .8;
  }

  String _estimate(Map file) {
    if (_fits(file, 'vram_total')) {
      return tr('Within GPU budget if memory is free');
    }
    if (_fits(file, 'ram_available')) return tr('Likely fits in available RAM');
    if ((file['size'] as num) > 0 && _memory('ram_available') > 0) {
      return tr('Little headroom or too large');
    }
    return tr('Memory fit unknown');
  }

  Map? _suggested(List<Map> group) {
    for (final key in ['vram_total', 'ram_available']) {
      final fitting = group.where((f) => _fits(f, key) && _blocked(f) == null);
      if (fitting.isNotEmpty) {
        return fitting.where((f) => f['quant'] == 'Q4_K_M').firstOrNull ??
            fitting.where((f) => f['recommended'] == true).firstOrNull ??
            fitting.last;
      }
    }
    return null;
  }

  Widget _variant(BuildContext context, Map file, Map? suggested) {
    final theme = Theme.of(context);
    final quant = file['quant'] as String? ?? '';
    final size = file['size'] as num;
    final parts = (file['paths'] as List?)?.length ?? 1;
    final issue = _blocked(file);
    final label = [
      if (quant.isNotEmpty) quant,
      if (size > 0) modelSize(size) else tr('Unknown'),
      if (parts > 1) '$parts ${tr('Files')}',
      if (identical(file, suggested)) tr('Recommended'),
    ].join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: identical(file, suggested)
          ? theme.colorScheme.secondaryContainer
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: theme.textTheme.titleSmall),
                  if (issue == null)
                    Text(_estimate(file), style: theme.textTheme.labelLarge),
                  const SizedBox(height: 4),
                  Text(
                    _precisionNote(quant, tr),
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    file['name'] as String,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (issue != null)
                    Text(
                      issue,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: tr('Download'),
              onPressed: _busy || issue != null ? null : () => _download(file),
              icon: const Icon(Icons.download),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _versions(BuildContext context, {required bool wide}) {
    if (_repo == null) {
      return [
        _heading(context, tr('Choose a model to compare versions.')),
        Text(
          tr(
            'The Q number indicates precision. Larger files usually need more memory.',
          ),
        ),
      ];
    }
    final groups = <String, List<Map>>{};
    for (final file in _files) {
      groups.putIfAbsent(_version(file), () => []).add(file);
    }
    // One choice across the repository. Keep the remaining versions grouped
    // and retain the explanations for blocked files.
    final suggested = _suggested(_files);
    final first = suggested == null ? null : _version(suggested);
    if (suggested != null && first != null) {
      final versions = groups[first]!;
      versions.remove(suggested);
      versions.insert(0, suggested);
    }
    final ordered = [
      if (first != null) MapEntry(first, groups[first]!),
      ...groups.entries.where((entry) => entry.key != first),
    ];
    return [
      if (!wide)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _repo = null;
                    _files = [];
                    _error = null;
                  }),
            icon: const Icon(Icons.arrow_back),
            label: Text(tr('Back')),
          ),
        ),
      Text(_repo!, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      if (_files.isEmpty)
        Text(tr('No downloadable GGUF files found.'))
      else ...[
        Text(
          tr(
            'The Q number indicates precision. Larger files usually need more memory.',
          ),
        ),
        Text(
          tr(
            'Estimates reserve 20% for context and overhead. Actual usage varies.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        for (final group in ordered) ...[
          if (group.key.isNotEmpty &&
              (group.value.length > 1 || groups.length > 1))
            _heading(context, group.key),
          for (final file in group.value) _variant(context, file, suggested),
        ],
      ],
    ];
  }

  Widget _pane(String name, List<Widget> items) => ListView(
    key: PageStorageKey('model-browser-$name'),
    primary: false,
    children: items,
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.hosted ? double.infinity : 760,
    height: widget.hosted ? double.infinity : 620,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide =
              constraints.maxWidth >= 860 &&
              MediaQuery.textScalerOf(context).scale(14) < 22;
          final browsing = wide || _repo == null;
          final guide = ModelGuide(
            runtime: widget.runtime,
            tr: widget.tr,
            task: _task,
            onChanged: (id) => setState(() => _task = id),
            onAsk: widget.onAsk,
            hardware: _hardware ?? widget.hardware,
            hasResults: _repos.isNotEmpty,
          );
          final showGuideOnRight = wide && _repos.isEmpty;
          final controls = <Widget>[
            if (!widget.hosted)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      "${tr('Download model')} · ${widget.runtime['name']}",
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Close'),
                    onPressed: _busy ? null : widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            _folder(context),
            if (browsing) ...[
              _searchBox(),
              if (!showGuideOnRight) guide,
              if (_pullProvider) _byName(),
            ],
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ];
          if (!wide) {
            return _pane(_repo == null ? 'repos' : 'files-$_repo', [
              ...controls,
              ...(_repo == null
                  ? _repositories(context)
                  : _versions(context, wide: false)),
            ]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 4,
                child: _pane('repos', [...controls, ..._repositories(context)]),
              ),
              const VerticalDivider(width: 28),
              Expanded(
                flex: 6,
                child: _pane(
                  'files-$_repo',
                  showGuideOnRight ? [guide] : _versions(context, wide: true),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
