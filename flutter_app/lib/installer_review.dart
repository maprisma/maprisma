import 'package:material_ui/material_ui.dart';
import 'install_folder.dart';
import 'providers_view.dart' show modelSize;
import 'task_card.dart';

/// What the user chose on the installer review: the build and the service.
class InstallerChoice {
  InstallerChoice(this.build);
  String build;
  bool startNow = false;
  bool startAtLogin = false;
}

/// The original installer owns each location. A manual preview has no
/// installer handle and must never fall back to a clean installation.
String maintenanceNotice(Object? reason) => switch (reason) {
  'external' || 'unsupported' =>
    'Use the original installer or package manager to repair or update this provider.',
  'running' => 'Stop this provider before repairing or updating it.',
  'current' => 'This version is already installed.',
  'downgrade' => 'A newer version is already installed.',
  _ => 'Maprisma could not verify this installation. No files were changed.',
};

/// The reviewed installation of a program (installers.preview): the release
/// and its files, where it goes, the hardware build and its user service.
class InstallerReview extends StatefulWidget {
  const InstallerReview({
    super.key,
    required this.preview,
    required this.choice,
    required this.tr,
    required this.onConfirm,
    required this.onCancel,
    this.root = '',
    this.onFolder,
  });
  final String root;
  final ValueChanged<String>? onFolder;
  final Map<String, dynamic> preview;
  final InstallerChoice choice;
  final String Function(String) tr;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  State<InstallerReview> createState() => _InstallerReviewState();
}

const _buildHelp = {
  'vulkan': 'Vulkan: any AMD or NVIDIA card, nothing else needed.',
  'rocm': 'ROCm: AMD, needs ROCm installed (/opt/rocm).',
  'cuda': 'CUDA: NVIDIA.',
  'cpu': 'CPU only: slow, for a test.',
};

class _InstallerReviewState extends State<InstallerReview> {
  @override
  Widget build(BuildContext context) {
    final p = widget.preview, tr = widget.tr, choice = widget.choice;
    if (p['command'] case final String command) {
      return TaskReview(
        title: Text(tr('Install {0}?').replaceAll('{0}', '${p['name']}')),
        content: SelectableText(command),
        actions: [
          TextButton(onPressed: widget.onCancel, child: Text(tr('Cancel'))),
          FilledButton(onPressed: widget.onConfirm, child: Text(tr('Install'))),
        ],
      );
    }
    final maintenance = p['maintenance'] as String?;
    final label = maintenance == 'repair' ? 'Repair' : 'Update';
    final version = '${p['version']}';
    final current = p['current_version'] as String? ?? '';
    final release = current.isNotEmpty && current != version
        ? '$current → $version'
        : version;
    final builds = [
      for (final b in p['builds'] as List? ?? const [])
        ((b as List)[0] as String, b[1] as String),
    ];
    final files = (p['files'] as List? ?? const []).cast<Map>();
    final gpu = p['gpu'] is Map ? p['gpu'] as Map : const {};
    final changed = maintenance == null && choice.build != (p['build'] ?? '');
    Widget fact(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 160, child: Text(tr(label))),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
    return TaskReview(
      title: Text(
        maintenance == null
            ? tr('Install {0}?').replaceAll('{0}', '${p['name']} · $version')
            : '${tr(label)} · ${p['name']} · $release',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'The download is checked against the checksum its release lists; nothing of it runs while it is installed.',
            ),
          ),
          const SizedBox(height: 16),
          for (final f in files)
            fact('Download', '${f['name']} · ${modelSize(f['size'] as num)}'),
          fact(
            'Program folder',
            '${p['folder']}\n${tr('Where the program goes. Each version gets its own folder in it.')}',
          ),
          if (maintenance != null) ...[
            if (choice.build.isNotEmpty) fact('Build', choice.build),
            Text(
              tr(
                'The program folder, build and service settings will stay the same.',
              ),
            ),
          ] else if (p['install_folder'] is String && widget.onFolder != null)
            InstallFolder(
              root: widget.root,
              tr: tr,
              onChanged: widget.onFolder!,
            ),
          if (p['models'] is String) fact('Model folder', '${p['models']}'),
          if (gpu.isNotEmpty && gpu['vendor'] != 'cpu')
            fact('GPU', '${gpu['name'] ?? gpu['vendor']}'),
          if (maintenance == null && builds.length > 1) ...[
            const SizedBox(height: 8),
            Text(tr('Build'), style: Theme.of(context).textTheme.titleSmall),
            RadioGroup<String>(
              groupValue: choice.build,
              onChanged: (value) =>
                  setState(() => choice.build = value ?? choice.build),
              child: Column(
                children: [
                  for (final (key, label) in builds)
                    RadioListTile<String>(
                      value: key,
                      title: Text(label),
                      subtitle: _buildHelp.containsKey(key)
                          ? Text(tr(_buildHelp[key]!))
                          : null,
                    ),
                ],
              ),
            ),
          ],
          if (maintenance == null && p['has_service'] == true) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              value: choice.startNow,
              title: Text(tr('Start now')),
              subtitle: Text(tr('Start it as soon as it is installed.')),
              onChanged: (value) => setState(() => choice.startNow = value),
            ),
            SwitchListTile(
              value: choice.startAtLogin,
              title: Text(tr('Start at login')),
              subtitle: Text(
                tr('Start it with every login (its user service).'),
              ),
              onChanged: (value) => setState(() => choice.startAtLogin = value),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: widget.onCancel, child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: widget.onConfirm,
          // Another build is looked up again before anything is installed.
          child: Text(
            tr(
              maintenance != null
                  ? label
                  : changed
                  ? 'Change'
                  : 'Install',
            ),
          ),
        ),
      ],
    );
  }
}
