import 'package:material_ui/material_ui.dart';

/// Topic summaries of the activity log by the chosen local helper: on only
/// for the helper the user approved here, by its consent id (agent, provider,
/// model). Another helper, model or server is off until approved again;
/// turning it off revokes the approval. The subtitle names where the project
/// and file names go and that they may go further (always shown).
class TopicSummariesSwitch extends StatelessWidget {
  const TopicSummariesSwitch({
    super.key,
    required this.helperId,
    required this.helperLabel,
    required this.settings,
    required this.enabled,
    required this.tr,
    required this.onUpdate,
  });

  final String helperId;
  final String helperLabel;
  final Map<String, dynamic> settings;
  final bool enabled;
  final String Function(String) tr;
  final void Function(Map<String, dynamic>) onUpdate;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: const ValueKey('topic-summaries'),
    title: Text(tr('Topic summaries by the local helper')),
    subtitle: Text(
      tr(
        'Sends project and file names from the activity log to {0}. It may pass them on to other services (for example a cloud model); Maprisma cannot check this.',
      ).replaceAll('{0}', helperLabel),
    ),
    value: settings['ai_activity_topics_helper'] == helperId,
    onChanged: enabled
        ? (on) => onUpdate({'ai_activity_topics_helper': on ? helperId : ''})
        : null,
  );
}
