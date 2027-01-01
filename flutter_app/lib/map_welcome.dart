import 'package:material_ui/material_ui.dart';
import 'app_look.dart' show AppSpace, StatusColors;
import 'map_smart_card.dart' show smartActionLabels;

const _separateMountHint =
    'Already have AI tools on another disk? Mount it first, then use Find existing AI before installing or downloading again.';
const _simplifyHint =
    'Reuse a shared model folder instead of downloading models again. Review duplicate files and unused services before changing anything.';

const _useLevels = {'ready': 'Ready', 'almost': 'Almost', 'missing': 'Not yet'};

/// The use cases: what this setup is good for, with their Ready, Almost and
/// Not yet. On the welcome page and in Help.
class UseCaseCards extends StatelessWidget {
  const UseCaseCards({
    super.key,
    required this.uses,
    required this.tr,
    this.onAction,
  });
  final List<Map<String, dynamic>> uses;
  final String Function(String) tr;
  final void Function(List<String> action)? onAction;

  Widget _stepTile(BuildContext context, Map f) {
    final scheme = Theme.of(context).colorScheme;
    final level = '${f['level']}';
    final action = [for (final x in f['action'] as List? ?? const []) '$x'];
    final label = action.isEmpty ? null : smartActionLabels[action.first];
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Text(
        const {'ok': '✓', 'hint': '→', 'warn': '⚠', 'error': '!'}[level] ?? '·',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: level == 'error'
              ? scheme.error
              : level == 'ok'
              ? StatusColors.okFor(context)
              : StatusColors.warnFor(context),
        ),
      ),
      title: Text('${f['title']}'),
      subtitle: '${f['text'] ?? ''}'.isEmpty ? null : Text('${f['text']}'),
      trailing: label == null || onAction == null
          ? null
          : OutlinedButton(
              onPressed: () => onAction!(action),
              child: Text(tr(label)),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Wrap(
      spacing: AppSpace.sm,
      runSpacing: AppSpace.sm,
      children: [
        for (final u in uses)
          SizedBox(
            width: 280,
            child: Card(
              key: ValueKey('use-${u['key']}'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpace.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${u['title']}', style: text.titleSmall),
                        ),
                        Chip(
                          label: Text(
                            tr(_useLevels[u['level']] ?? '${u['level']}'),
                          ),
                        ),
                      ],
                    ),
                    Text('${u['blurb']}'),
                    if ((u['have'] as List? ?? const []).isNotEmpty)
                      Text('✓ ${(u['have'] as List).take(5).join(', ')}'),
                    for (final s
                        in (u['steps'] as List? ?? const []).cast<Map>().take(
                          2,
                        ))
                      _stepTile(context, s),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class MapWelcome extends StatelessWidget {
  const MapWelcome({
    super.key,
    required this.tr,
    required this.busy,
    required this.skipSearch,
    required this.searched,
    required this.onLook,
    required this.onSkip,
    required this.onAgents,
    this.onFirstAgent,
    this.onExplore,
    this.uses = const [],
    this.onAction,
  });
  final String Function(String) tr;
  final bool busy, skipSearch, searched;
  final VoidCallback onLook, onSkip, onAgents;
  final VoidCallback? onFirstAgent, onExplore;
  final List<Map<String, dynamic>> uses;
  final void Function(List<String> action)? onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final size = MediaQuery.sizeOf(context);
    final short = size.height < 560;
    final find = !skipSearch && !searched;
    const privacy =
        'Only this PC is inspected. Nothing is sent and no detected program is run. You can skip the disk search.';
    void explain() {
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Tools on another drive?')),
          content: SingleChildScrollView(
            child: Text(
              '${tr(_separateMountHint)}\n\n${tr(_simplifyHint)}\n\n${tr(privacy)}',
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
    }

    // Keep room for the first-use Agents list below, even on a short
    // desktop. Wrapping and scrolling keep every action keyboard reachable.
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: short
              ? size.height * .28
              : (size.height * .31).clamp(140, 265),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text(
                    tr('What would you like to do?'),
                    key: const ValueKey('welcome-intro'),
                    style: text.titleMedium,
                  ),
                  if (find)
                    TextButton(
                      key: const ValueKey('welcome-details'),
                      onPressed: explain,
                      child: Text(tr('Tools on another drive?')),
                    ),
                ],
              ),
              if (find)
                Text(
                  tr(short ? 'Local scan only. Nothing is sent.' : privacy),
                  style: text.bodySmall,
                ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (find)
                    FilledButton(
                      onPressed: busy ? null : onLook,
                      child: Text(tr('Find my AI tools')),
                    ),
                  if (onFirstAgent != null)
                    OutlinedButton(
                      onPressed: busy ? null : onFirstAgent,
                      child: Text(tr('Set up my first AI')),
                    ),
                  if (onExplore != null)
                    TextButton(
                      onPressed: busy ? null : onExplore,
                      child: Text(tr('Explore the map')),
                    ),
                  if (find)
                    TextButton(
                      onPressed: busy ? null : onSkip,
                      child: Text(tr('Skip')),
                    ),
                  TextButton(
                    onPressed: busy ? null : onAgents,
                    child: Text(tr('Agents')),
                  ),
                ],
              ),
              if (uses.isNotEmpty) ...[
                const SizedBox(height: AppSpace.md),
                Text(tr('What you can do with it'), style: text.titleMedium),
                const SizedBox(height: AppSpace.sm),
                UseCaseCards(
                  uses: uses,
                  tr: tr,
                  onAction: busy ? null : onAction,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SetupProgress extends StatelessWidget {
  const SetupProgress({
    super.key,
    required this.tr,
    required this.enabling,
    required this.onClose,
  });
  final String Function(String) tr;
  final bool enabling;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    Widget step(String label, {required bool active, bool done = false}) =>
        ListTile(
          leading: active
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  done
                      ? Icons.check_circle_outline
                      : Icons.radio_button_unchecked,
                ),
          title: Text(label),
        );
    return Stack(
      children: [
        ModalBarrier(
          color: Colors.black38,
          onDismiss: onClose,
          semanticsLabel: tr('Close'),
        ),
        Center(
          child: Card(
            margin: const EdgeInsets.all(20),
            child: SizedBox(
              width: 360,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    ListTile(
                      title: Text(
                        'Maprisma',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      trailing: IconButton(
                        icon: Icon(Icons.close, semanticLabel: tr('Close')),
                        onPressed: onClose,
                      ),
                    ),
                    step(
                      [
                        tr('Agents'),
                        tr('Local LLMs'),
                        tr('Online providers'),
                      ].join(' ? '),
                      active: !enabling,
                      done: enabling,
                    ),
                    step(
                      '${tr('Add-ons')} ? ${tr('Switch on')}',
                      active: enabling,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
