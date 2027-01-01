import 'package:material_ui/material_ui.dart';

typedef ClientChoice = ({String id, String target});

Future<ClientChoice?> chooseDesktopClient(
  BuildContext context,
  List clients,
  String Function(String) tr,
) => showDialog<ClientChoice>(
  context: context,
  builder: (context) => AlertDialog(
    scrollable: true,
    title: Text(tr('Desktop apps')),
    content: SizedBox(
      width: 440,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'Opening an app or website leaves your model settings unchanged.',
            ),
          ),
          for (final client in clients.whereType<Map>()) ...[
            const Divider(height: 28),
            Text(
              client['name'] as String,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                if (client['installed'] == true)
                  FilledButton.tonalIcon(
                    key: ValueKey('app-${client['id']}'),
                    onPressed: () => Navigator.pop<ClientChoice>(context, (
                      id: client['id'] as String,
                      target: 'desktop',
                    )),
                    icon: const Icon(Icons.desktop_windows_outlined, size: 18),
                    label: Text(switch (client['shared_app']) {
                      final String name when name.isNotEmpty =>
                        "${tr('Open app')} · $name",
                      _ => tr('Open app'),
                    }),
                  )
                else if (client['install_command'] case final String command
                    when command.isNotEmpty)
                  FilledButton.tonalIcon(
                    key: ValueKey('install-${client['id']}'),
                    onPressed: () => Navigator.pop<ClientChoice>(context, (
                      id: command,
                      target: 'install',
                    )),
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: Text(tr('Install')),
                  ),
                Tooltip(
                  message: client['web_url'] as String,
                  child: OutlinedButton.icon(
                    key: ValueKey('web-${client['id']}'),
                    onPressed: () => Navigator.pop<ClientChoice>(context, (
                      id: client['id'] as String,
                      target: 'web',
                    )),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(tr('Open website')),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Close')),
      ),
    ],
  ),
);

Future<String?> chooseOllamaModel(
  BuildContext context, {
  required String agent,
  required String project,
  required bool running,
  required List<String> models,
  required String Function(String) tr,
}) {
  final available = running && models.isNotEmpty;
  String? model;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(tr('Start with Ollama')),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(agent, style: Theme.of(context).textTheme.titleMedium),
              Text('${tr('Default folder')} · $project'),
              const SizedBox(height: 16),
              if (!available)
                Text(
                  tr(
                    running
                        ? 'Add a local model in Ollama, then try again.'
                        : 'Start Ollama, then try again.',
                  ),
                )
              else ...[
                Text(
                  tr(
                    'Use this model only for this terminal session. Your default settings stay unchanged.',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButton<String>(
                  key: const ValueKey('ollama-model'),
                  isExpanded: true,
                  itemHeight: null,
                  hint: Text(tr('Choose a model')),
                  value: model,
                  onChanged: (value) => update(() => model = value),
                  items: [
                    for (final name in models)
                      DropdownMenuItem(value: name, child: Text(name)),
                  ],
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr(available ? 'Cancel' : 'Close')),
          ),
          if (available)
            FilledButton(
              key: const ValueKey('start-ollama-approved'),
              onPressed: model == null
                  ? null
                  : () => Navigator.pop(context, model),
              child: Text(tr('Start')),
            ),
        ],
      ),
    ),
  );
}
