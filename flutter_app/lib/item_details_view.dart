import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'app_look.dart';
import 'task_card.dart';

String _size(int? bytes, String Function(String) tr) {
  if (bytes == null) return tr('Unknown');
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  return '${(bytes / 1048576).toStringAsFixed(1)} MiB';
}

/// Only local metadata and cached answers. No server starts on inspection.
class ItemDetailsView extends StatefulWidget {
  const ItemDetailsView({
    super.key,
    required this.details,
    required this.tr,
    required this.onClose,
    this.access,
  });
  final Map<String, dynamic> details;
  final String Function(String) tr;
  final VoidCallback onClose;
  final Widget? access;

  @override
  State<ItemDetailsView> createState() => _ItemDetailsViewState();
}

class _ItemDetailsViewState extends State<ItemDetailsView> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final details = widget.details;
    final tr = widget.tr;
    final text = Theme.of(context).textTheme;
    final tools = (details['tools'] as List? ?? const []).cast<List>();
    final params = (details['parameters'] as List? ?? const []).cast<List>();
    final prompts = (details['prompts'] as List? ?? const []).cast<List>();
    final members = (details['members'] as List? ?? const []).cast<Map>();
    final mcp = details['server'] is String || tools.isNotEmpty;
    final sections = (details['sections'] as List).cast<Map>();
    final agents = mcp
        ? (details['agents'] as List? ?? const [])
        : [
            if (sections.isNotEmpty)
              for (final row in sections.first['rows'] as List) row[0],
          ];
    final checked = '${details['checked'] ?? ''}'.replaceFirst('T', ' ');
    final failed = details['cache_status'] == 'failed';
    final total = members.fold<int>(0, (sum, m) => sum + (m['bytes'] as int));
    final partial =
        details['partial'] == true || members.any((m) => m['partial'] == true);
    final bytes = [
      ...tools,
      ...prompts,
    ].fold<int>(0, (n, t) => n + utf8.encode('${t[1]}').length);
    bool matches(Object value) =>
        value.toString().toLowerCase().contains(query);
    Widget group(String title, List<Widget> children) => ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(title),
      children: children,
    );
    final results = <Widget>[
      for (final (i, t) in tools.indexed)
        if (matches(t) || (i < params.length && matches(params[i])))
          _DetailRow(
            label: '${t[0]}',
            value: [
              if ('${t[1]}'.isNotEmpty) '${t[1]}',
              if (i < params.length && params[i].isNotEmpty)
                '${tr('Parameters')} · ${params[i].join(', ')}',
            ].join('\n'),
          ),
      for (final p in prompts)
        if (matches(p))
          _DetailRow(label: '${tr('Prompts')} · ${p[0]}', value: '${p[1]}'),
      for (final m in members)
        if (matches(m['path']) || matches(m['description']))
          ExpansionTile(
            key: ValueKey(m['path']),
            tilePadding: EdgeInsets.zero,
            title: Text('${m['path']}'),
            subtitle: Text(
              m['description'] == '—'
                  ? tr('No description available')
                  : '${m['description']}',
            ),
            children: [
              _DetailRow(
                label: tr('Instructions'),
                value: _size(m['instructions'] as int?, tr),
              ),
              _DetailRow(
                label: tr('Measured files'),
                value: [
                  '${m['files']} · ${_size(m['bytes'] as int, tr)}',
                  if (m['partial'] == true) tr('Partial'),
                ].join(' · '),
              ),
              for (final (key, label) in const [
                ('scripts', 'Scripts'),
                ('references', 'References'),
                ('assets', 'Assets'),
              ])
                if (m[key] != 0)
                  _DetailRow(label: tr(label), value: '${m[key]}'),
            ],
          ),
    ];
    return TaskReview(
      title: Text('${details['title']}', style: text.titleLarge),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mcp) ...[
            Text(
              [
                details['server'],
                details['implementation'],
              ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
              style: text.titleMedium,
            ),
            if ('${details['purpose'] ?? ''}'.isNotEmpty) ...[
              Text('${details['purpose']}'),
              Text(
                "${tr('Example')} · ${details['example']}",
                style: text.bodySmall,
              ),
            ],
            if (checked.isNotEmpty) Text('${tr('Last checked')} · $checked'),
            if (failed) Text(tr('Failed')),
            if (tools.isNotEmpty || prompts.isNotEmpty)
              Text(
                '${tools.length} ${tr('Tools')} · ${prompts.length} ${tr('Prompts')} · ${tr('Cached descriptions')} ${_size(bytes, tr)}',
              ),
          ] else if (members.isNotEmpty || partial)
            Text(
              '${members.length} ${tr('Skills')} · ${tr('Skill content')} ${_size(total, tr)}${partial ? ' · ${tr('Partial')}' : ''}',
              style: text.titleMedium,
            ),
          Text(
            '${tr('Used by')} · ${agents.isEmpty ? tr('None') : agents.join(', ')}',
          ),
          ?widget.access,
          const Divider(),
          if (mcp && tools.isEmpty && !failed)
            Text(
              tr(
                details['cache_status'] == 'ok'
                    ? 'The last check returned no tools.'
                    : 'No saved tools. Open Connections to request a list. This can start a program or contact a service.',
              ),
            ),
          if (mcp && (tools.isNotEmpty || prompts.isNotEmpty))
            Text(
              tr(
                'These descriptions came from the server at the last check. Access may have changed.',
              ),
              style: text.bodySmall,
            ),
          if (mcp) Text(tr('Resource scope unknown'), style: text.bodySmall),
          if (tools.length + prompts.length + members.length > 4)
            TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                labelText: tr('Search'),
              ),
              onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            ),
          if (query.isNotEmpty && results.isEmpty)
            Text(tr('No matching items')),
          ...results,
          if (!mcp && members.isEmpty && sections.length > 1)
            for (final r in sections.last['rows'] as List)
              _DetailRow(label: '${r[0]}', value: '${r[1]}'),
          group(tr('Settings'), [
            for (final section in mcp ? sections : sections.take(1)) ...[
              Text('${section['heading']}', style: text.titleSmall),
              for (final r in section['rows'] as List)
                _DetailRow(label: '${r[0]}', value: '${r[1]}', hint: '${r[2]}'),
            ],
            if ('${details['missing'] ?? ''}'.isNotEmpty)
              Text('${details['missing_title']} · ${details['missing']}'),
          ]),
          group(tr('Help'), [
            Text('${details['intro']}'),
            Text(
              tr(
                mcp
                    ? 'Check the command or address for each agent. Even local tools can send results to an online assistant.'
                    : 'Every agent reading this folder can use its skills. Check SKILL.md for commands and review any scripts before use.',
              ),
            ),
          ]),
        ],
      ),
      actions: const [],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value, this.hint = ''});

  final String label;
  final String value;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final name = Text(label, style: Theme.of(context).textTheme.labelLarge);
    final detail = SelectableText(value);
    return Tooltip(
      message: hint,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: LayoutBuilder(
          builder: (context, box) {
            if (value.isEmpty) return name;
            if (box.maxWidth < 440 ||
                MediaQuery.textScalerOf(context).scale(14) > 18) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, detail],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 160, child: name),
                const SizedBox(width: AppSpace.sm),
                Expanded(child: detail),
              ],
            );
          },
        ),
      ),
    );
  }
}
