import 'task_card.dart';
import 'install_folder.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_theme.dart' show monoFont;

String actionLabel(String action) =>
    const {
      'install': 'Install',
      'update': 'Update',
      'uninstall': 'Remove',
      'login': 'Sign in…',
      'logout': 'Sign out',
      'verify': 'Send the test question',
    }[action] ??
    'Continue';

class AgentActionReview extends StatelessWidget {
  const AgentActionReview({
    super.key,
    required this.plan,
    required this.tr,
    required this.onConfirm,
    required this.onCancel,
    this.root = '',
    this.onFolder,
    this.folderUnavailable = false,
  });
  final bool folderUnavailable;
  final String root;
  final ValueChanged<String>? onFolder;
  final Map<String, dynamic> plan;
  final String Function(String) tr;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  @override
  Widget build(BuildContext context) => TaskReview(
    title: Text(
      '${tr(actionLabel(plan['action'] as String))} · ${plan['name']}',
    ),
    content: SizedBox(
      width: 600,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plan['external'] == true)
              Text(
                tr(
                  'This runs in a separate terminal; passwords are entered there. Refresh when it finishes.',
                ),
              ),
            if ((plan['note'] as String? ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(plan['note'] as String),
              ),
            if (plan['install_folder'] is String && onFolder != null) ...[
              const SizedBox(height: 12),
              Text(
                tr('Program folder'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              SelectableText(
                root.isEmpty
                    ? tr('Default folder')
                    : plan['install_folder'] as String,
              ),
              if (folderUnavailable)
                Text(
                  tr('Folder unavailable'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              InstallFolder(root: root, tr: tr, onChanged: onFolder!),
            ],
            if ((plan['commands'] as List).isNotEmpty)
              SelectableText(
                (plan['commands'] as List).join('\n'),
                style: TextStyle(fontFamily: monoFont(context)),
              ),
            if ((plan['url'] as String? ?? '').isNotEmpty)
              SelectableText(plan['url'] as String),
            if ((plan['data'] as List).isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                tr(
                  'What stays: {0}',
                ).replaceAll('{0}', (plan['data'] as List).join(', ')),
              ),
            ],
            if (plan['runnable'] != true)
              Text(tr('Not available in this version')),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: onCancel, child: Text(tr('Cancel'))),
      if ((plan['commands'] as List).isNotEmpty)
        TextButton(
          onPressed: () => Clipboard.setData(
            ClipboardData(text: (plan['commands'] as List).join('\n')),
          ),
          child: Text(tr('Copy command')),
        ),
      if (plan['runnable'] == true)
        FilledButton(onPressed: onConfirm, child: Text(tr('Continue'))),
    ],
  );
}
